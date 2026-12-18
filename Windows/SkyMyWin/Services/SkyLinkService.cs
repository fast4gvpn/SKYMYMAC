using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows.Media.Imaging;
using QRCoder;

namespace SkyMyWin.Services;

public sealed class SkyLinkPeerInfo
{
    public string Id { get; set; } = "";
    public string Name { get; set; } = "";
    public string Platform { get; set; } = "";
    public string Host { get; set; } = "";
    public int Port { get; set; } = 49589;
    public DateTime LastSeen { get; set; } = DateTime.UtcNow;
    public string DisplayLabel => $"{Name} ({Host})";
}

public sealed class SkyLinkEnvelopeDto
{
    [JsonPropertyName("v")] public int V { get; set; } = 1;
    [JsonPropertyName("from")] public string From { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("nonce")] public string Nonce { get; set; } = "";
    [JsonPropertyName("ct")] public string Ct { get; set; } = "";
    [JsonPropertyName("tag")] public string Tag { get; set; } = "";
}

public sealed class SkyLinkPayloadDto
{
    [JsonPropertyName("kind")] public string Kind { get; set; } = "";
    [JsonPropertyName("text")] public string? Text { get; set; }
    [JsonPropertyName("dataB64")] public string? DataB64 { get; set; }
    [JsonPropertyName("hash")] public string Hash { get; set; } = "";
}

internal sealed class SkyLinkBeaconDto
{
    [JsonPropertyName("magic")] public string Magic { get; set; } = "SKYLINK1";
    [JsonPropertyName("id")] public string Id { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("platform")] public string Platform { get; set; } = "windows";
    [JsonPropertyName("port")] public int Port { get; set; } = 49589;
}

/// <summary>
/// Wire-compatible AES-256-GCM SkyLink engine matching macOS SkyLinkManager.swift + built-in iPhone/iPad Direct QR Web Portal.
/// </summary>
public sealed class SkyLinkService : IDisposable
{
    public const int DiscoveryPort = 49588;
    public const int SyncPort = 49589;
    public const int MobilePortalPort = 49590;
    public const int MaxSyncBytes = 15 * 1024 * 1024;
    public const int MaxWireBytes = MaxSyncBytes * 2;
    private const int MaxPeers = 16;
    private const int MaxHeaderBytes = 16 * 1024;
    private const int MaxPortalClipBytes = 1 * 1024 * 1024;

    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();

    public string DeviceId { get; }
    public string DeviceName { get; } = Environment.MachineName;
    public string PairingPin { get; private set; }
    public bool IsRunning { get; private set; }
    public bool AutoOpenHandoffLinks { get; set; } = false;

    public event Action<string>? StatusChanged;
    public event Action? PeersChanged;
    public event Action<string, string>? NotificationRequested;

    private readonly ConcurrentDictionary<string, SkyLinkPeerInfo> _peers = new();
    private readonly ConcurrentDictionary<string, byte> _verifiedPeerIds = new();
    private readonly ConcurrentDictionary<string, (int Count, DateTime? LockedUntil)> _authFailures = new();
    private readonly HashSet<string> _seenNonces = new();
    private readonly Queue<string> _seenNonceOrder = new();
    private readonly object _nonceLock = new();
    private readonly SemaphoreSlim _tcpSemaphore = new(8, 8);
    private readonly SemaphoreSlim _portalSemaphore = new(8, 8);

    private CancellationTokenSource? _cts;
    private UdpClient? _udpClient;
    private TcpListener? _tcpListener;
    private TcpListener? _portalListener;
    private System.Windows.Threading.DispatcherTimer? _clipTimer;

    private string _portalSessionToken = GenerateSessionToken();
    private uint _lastClipboardSeq;
    private string _lastAppliedRemoteHash = "";
    private string _lastSentHash = "";
    private string _latestClipboardTextCache = "";

    private static readonly string SettingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac", "skylink.json");

    public SkyLinkService()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
        var (id, pin) = LoadOrCreateIdentity();
        DeviceId = id;
        PairingPin = pin;
    }

    public IReadOnlyList<SkyLinkPeerInfo> GetPeers() =>
        _peers.Values.OrderByDescending(p => p.LastSeen).ToList();

    public void SetPin(string rawPin)
    {
        var digits = new string(rawPin.Where(char.IsDigit).Take(6).ToArray());
        if (digits.Length == 6)
        {
            PairingPin = digits;
            _portalSessionToken = GenerateSessionToken();
            _verifiedPeerIds.Clear();
            SaveIdentity();
            StatusChanged?.Invoke($"Đã lưu mã PIN ghép đôi: {PairingPin}");
        }
    }

    public string RegeneratePin()
    {
        PairingPin = RandomNumberGenerator.GetInt32(100000, 1000000).ToString();
        _portalSessionToken = GenerateSessionToken();
        _verifiedPeerIds.Clear();
        SaveIdentity();
        StatusChanged?.Invoke($"Đã tạo mã PIN mới: {PairingPin}");
        return PairingPin;
    }

    private static string GenerateSessionToken() =>
        Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();

    public string GetMobilePortalUrl()
    {
        var ip = GetLocalIPv4() ?? "127.0.0.1";
        return $"http://{ip}:{MobilePortalPort}/?token={_portalSessionToken}";
    }

    public BitmapImage GenerateMobilePortalQrImage()
    {
        using var gen = new QRCodeGenerator();
        using var data = gen.CreateQrCode(GetMobilePortalUrl(), QRCodeGenerator.ECCLevel.M);
        var pngQr = new PngByteQRCode(data);
        byte[] bytes = pngQr.GetGraphic(8);
        var bmp = new BitmapImage();
        using var ms = new MemoryStream(bytes);
        bmp.BeginInit();
        bmp.CacheOption = BitmapCacheOption.OnLoad;
        bmp.StreamSource = ms;
        bmp.EndInit();
        bmp.Freeze();
        return bmp;
    }

    public void Start()
    {
        if (IsRunning) return;
        IsRunning = true;
        _portalSessionToken = GenerateSessionToken();
        _lastClipboardSeq = GetClipboardSequenceNumber();
        _cts = new CancellationTokenSource();
        var token = _cts.Token;

        StartTcpSyncServer(token);
        StartUdpDiscovery(token);
        StartMobileWebPortal(token);

        _clipTimer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = TimeSpan.FromMilliseconds(850)
        };
        _clipTimer.Tick += (_, _) => CheckOutgoingClipboard();
        _clipTimer.Start();

        StatusChanged?.Invoke("Đang bật SkyLink — tự động dò máy Mac & sẵn sàng cổng QR cho iPhone/iPad.");
    }

    public void Stop()
    {
        if (!IsRunning) return;
        IsRunning = false;
        _clipTimer?.Stop();
        _clipTimer = null;
        try { _cts?.Cancel(); } catch { }
        try { _cts?.Dispose(); } catch { }
        _cts = null;
        try { _udpClient?.Close(); } catch { }
        _udpClient = null;
        try { _tcpListener?.Stop(); } catch { }
        _tcpListener = null;
        try { _portalListener?.Stop(); } catch { }
        _portalListener = null;
        _peers.Clear();
        _verifiedPeerIds.Clear();
        _authFailures.Clear();
        lock (_nonceLock)
        {
            _seenNonces.Clear();
            _seenNonceOrder.Clear();
        }
        PeersChanged?.Invoke();
        StatusChanged?.Invoke("Đã tắt đồng bộ SkyLink.");
    }

    public void AddManualPeer(string ip)
    {
        ip = ip.Trim();
        if (string.IsNullOrEmpty(ip)) return;
        var peer = new SkyLinkPeerInfo
        {
            Id = $"manual-{ip}",
            Name = $"Mac ({ip})",
            Platform = "macos",
            Host = ip,
            Port = SyncPort,
            LastSeen = DateTime.UtcNow
        };
        _peers[peer.Id] = peer;
        PeersChanged?.Invoke();
        _ = SendPayloadAsync(new SkyLinkPayloadDto
        {
            Kind = "ping",
            Text = DeviceName,
            Hash = Guid.NewGuid().ToString("N")
        }, new[] { peer });
        StatusChanged?.Invoke($"Đã thêm máy Mac {ip} & gửi tín hiệu kiểm tra.");
    }

    public async Task SendHandoffUrlAsync(string rawUrl)
    {
        rawUrl = rawUrl.Trim();
        if (string.IsNullOrEmpty(rawUrl)) return;
        if (!rawUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
            !rawUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            rawUrl = "https://" + rawUrl;
        }
        var targets = GetPeers();
        if (targets.Count == 0)
        {
            StatusChanged?.Invoke("Chưa tìm thấy máy Mac nào cùng mạng Wi-Fi/LAN.");
            return;
        }
        await SendPayloadAsync(new SkyLinkPayloadDto
        {
            Kind = "url",
            Text = rawUrl,
            Hash = Sha256Hex(Encoding.UTF8.GetBytes(rawUrl))
        }, targets);
        StatusChanged?.Invoke($"Đã gửi link Handoff sang {targets.Count} máy Mac!");
    }

    public async Task SendFileAsync(string filePath)
    {
        var targets = GetPeers();
        if (targets.Count == 0)
        {
            StatusChanged?.Invoke("Chưa có máy Mac kết nối để gửi tệp.");
            return;
        }
        var fi = new FileInfo(filePath);
        if (!fi.Exists || fi.Length > MaxSyncBytes)
        {
            StatusChanged?.Invoke("Tệp không tồn tại hoặc vượt quá giới hạn gửi nhanh 15 MB.");
            return;
        }
        byte[] bytes = await File.ReadAllBytesAsync(filePath);
        await SendPayloadAsync(new SkyLinkPayloadDto
        {
            Kind = "file",
            Text = fi.Name,
            DataB64 = Convert.ToBase64String(bytes),
            Hash = Sha256Hex(bytes)
        }, targets);
        StatusChanged?.Invoke($"Đã gửi tệp '{fi.Name}' sang Mac!");
    }

    // MARK: - AES-256-GCM Encryption (Bit-for-bit compatible with Swift CryptoKit)

    public static byte[] DeriveKey(string pin) =>
        SHA256.HashData(Encoding.UTF8.GetBytes("SkyMyMac-SkyLink-v1:" + pin));

    public static string Sha256Hex(byte[] data) =>
        Convert.ToHexString(SHA256.HashData(data)).ToLowerInvariant();

    public static byte[] EnvelopeAAD(int v, string from, string name) =>
        Encoding.UTF8.GetBytes($"{v}|{from}|{name}");

    public static bool IsSafeHandoffUrl(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return false;
        if (!Uri.TryCreate(raw.Trim(), UriKind.Absolute, out var uri)) return false;
        if (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps) return false;
        if (string.IsNullOrEmpty(uri.Host) || !string.IsNullOrEmpty(uri.UserInfo)) return false;
        return true;
    }

    public byte[] EncryptPayload(SkyLinkPayloadDto payload)
    {
        byte[] key = DeriveKey(PairingPin);
        byte[] plain = JsonSerializer.SerializeToUtf8Bytes(payload);
        byte[] nonce = RandomNumberGenerator.GetBytes(12);
        byte[] ct = new byte[plain.Length];
        byte[] tag = new byte[16];
        byte[] aad = EnvelopeAAD(1, DeviceId, DeviceName);
        using var aes = new AesGcm(key, 16);
        aes.Encrypt(nonce, plain, ct, tag, aad);

        var env = new SkyLinkEnvelopeDto
        {
            V = 1,
            From = DeviceId,
            Name = DeviceName,
            Nonce = Convert.ToBase64String(nonce),
            Ct = Convert.ToBase64String(ct),
            Tag = Convert.ToBase64String(tag)
        };
        return JsonSerializer.SerializeToUtf8Bytes(env);
    }

    public (SkyLinkEnvelopeDto Env, SkyLinkPayloadDto Payload) DecryptEnvelope(byte[] raw)
    {
        var env = JsonSerializer.Deserialize<SkyLinkEnvelopeDto>(raw)
                  ?? throw new InvalidOperationException("Invalid envelope");
        if (env.V != 1)
            throw new InvalidOperationException("Unsupported envelope version");
        byte[] key = DeriveKey(PairingPin);
        byte[] nonce = Convert.FromBase64String(env.Nonce);
        byte[] ct = Convert.FromBase64String(env.Ct);
        byte[] tag = Convert.FromBase64String(env.Tag);
        byte[] plain = new byte[ct.Length];
        byte[] aad = EnvelopeAAD(env.V, env.From, env.Name);
        using var aes = new AesGcm(key, 16);
        aes.Decrypt(nonce, ct, tag, plain, aad);
        var payload = JsonSerializer.Deserialize<SkyLinkPayloadDto>(plain)
                      ?? throw new InvalidOperationException("Invalid payload");
        return (env, payload);
    }

    private bool CheckAndRecordNonce(string nonce)
    {
        lock (_nonceLock)
        {
            if (!_seenNonces.Add(nonce)) return false;
            _seenNonceOrder.Enqueue(nonce);
            while (_seenNonceOrder.Count > 512)
            {
                _seenNonces.Remove(_seenNonceOrder.Dequeue());
            }
            return true;
        }
    }

    private bool IsIpLockedOut(string ip)
    {
        if (_authFailures.TryGetValue(ip, out var entry) && entry.LockedUntil is DateTime until)
        {
            if (DateTime.UtcNow < until) return true;
            _authFailures.TryRemove(ip, out _);
        }
        return false;
    }

    private void RecordAuthFailure(string ip)
    {
        _authFailures.AddOrUpdate(
            ip,
            _ => (1, null),
            (_, prev) =>
            {
                int next = prev.Count + 1;
                return (next, next >= 5 ? DateTime.UtcNow.AddSeconds(60) : null);
            });
    }

    private void ClearAuthFailure(string ip) => _authFailures.TryRemove(ip, out _);

    // MARK: - UDP Discovery & TCP Framed Sync

    private void StartUdpDiscovery(CancellationToken token)
    {
        try
        {
            _udpClient = new UdpClient();
            _udpClient.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            _udpClient.Client.Bind(new IPEndPoint(IPAddress.Any, DiscoveryPort));
            _udpClient.EnableBroadcast = true;

            _ = Task.Run(async () =>
            {
                while (!token.IsCancellationRequested)
                {
                    try
                    {
                        var res = await _udpClient.ReceiveAsync(token);
                        var beacon = JsonSerializer.Deserialize<SkyLinkBeaconDto>(res.Buffer);
                        if (beacon != null && beacon.Magic == "SKYLINK1" && beacon.Id != DeviceId && beacon.Port == SyncPort)
                        {
                            var hostIp = res.RemoteEndPoint.Address.ToString();
                            bool isNew = !_peers.ContainsKey(beacon.Id);
                            if (isNew && _peers.Count >= MaxPeers) continue;
                            var peerInfo = new SkyLinkPeerInfo
                            {
                                Id = beacon.Id,
                                Name = beacon.Name,
                                Platform = beacon.Platform,
                                Host = hostIp,
                                Port = SyncPort,
                                LastSeen = DateTime.UtcNow
                            };
                            _peers[beacon.Id] = peerInfo;
                            if (isNew)
                            {
                                _ = SendPayloadAsync(new SkyLinkPayloadDto
                                {
                                    Kind = "ping",
                                    Text = DeviceName,
                                    Hash = Guid.NewGuid().ToString("N")
                                }, new[] { peerInfo });
                            }
                            System.Windows.Application.Current?.Dispatcher.Invoke(() =>
                            {
                                PeersChanged?.Invoke();
                                if (isNew)
                                    StatusChanged?.Invoke($"Đã tìm thấy {beacon.Name} ({hostIp})");
                            });
                        }
                    }
                    catch { if (token.IsCancellationRequested) break; }
                }
            }, token);

            _ = Task.Run(async () =>
            {
                while (!token.IsCancellationRequested)
                {
                    try
                    {
                        var pkt = JsonSerializer.SerializeToUtf8Bytes(new SkyLinkBeaconDto
                        {
                            Magic = "SKYLINK1",
                            Id = DeviceId,
                            Name = DeviceName,
                            Platform = "windows",
                            Port = SyncPort
                        });
                        await _udpClient.SendAsync(pkt, pkt.Length, new IPEndPoint(IPAddress.Broadcast, DiscoveryPort));

                        var cutoff = DateTime.UtcNow.AddSeconds(-25);
                        bool removed = false;
                        foreach (var kv in _peers)
                        {
                            if (!kv.Key.StartsWith("manual-") && kv.Value.LastSeen < cutoff)
                            {
                                if (_peers.TryRemove(kv.Key, out _)) removed = true;
                            }
                        }
                        if (removed)
                            System.Windows.Application.Current?.Dispatcher.Invoke(() => PeersChanged?.Invoke());
                    }
                    catch { }
                    await Task.Delay(4500, token);
                }
            }, token);
        }
        catch (Exception ex)
        {
            StatusChanged?.Invoke($"Cảnh báo cổng UDP dò tự động: {ex.Message}");
        }
    }

    private void StartTcpSyncServer(CancellationToken token)
    {
        try
        {
            _tcpListener = new TcpListener(IPAddress.Any, SyncPort);
            _tcpListener.Start();
            _ = Task.Run(async () =>
            {
                while (!token.IsCancellationRequested)
                {
                    try
                    {
                        var client = await _tcpListener.AcceptTcpClientAsync(token);
                        _ = HandleIncomingTcpClientAsync(client, token);
                    }
                    catch { if (token.IsCancellationRequested) break; }
                }
            }, token);
        }
        catch (Exception ex)
        {
            StatusChanged?.Invoke($"Không mở được cổng TCP {SyncPort}: {ex.Message}");
        }
    }

    private async Task HandleIncomingTcpClientAsync(TcpClient client, CancellationToken token)
    {
        if (!_tcpSemaphore.Wait(0))
        {
            try { client.Close(); } catch { }
            return;
        }
        try
        {
            using (client)
            {
                var remoteIp = (client.Client.RemoteEndPoint as IPEndPoint)?.Address.ToString() ?? "unknown";
                if (IsIpLockedOut(remoteIp)) return;
                try
                {
                    using var connCts = CancellationTokenSource.CreateLinkedTokenSource(token);
                    connCts.CancelAfter(TimeSpan.FromSeconds(25));
                    using var stream = client.GetStream();
                    byte[] lenBuf = new byte[4];
                    await ReadExactAsync(stream, lenBuf, 4, connCts.Token);
                    int len = (lenBuf[0] << 24) | (lenBuf[1] << 16) | (lenBuf[2] << 8) | lenBuf[3];
                    if (len <= 0 || len > MaxWireBytes) return;

                    byte[] body = await ReadChunkedExactAsync(stream, len, connCts.Token);

                    var (env, payload) = DecryptEnvelope(body);
                    if (env.From == DeviceId) return;
                    if (!CheckAndRecordNonce(env.Nonce)) return;
                    ClearAuthFailure(remoteIp);

                    _verifiedPeerIds[env.From] = 1;
                    if (!string.IsNullOrEmpty(remoteIp) && remoteIp != "unknown" &&
                        (_peers.ContainsKey(env.From) || _peers.Count < MaxPeers))
                    {
                        _peers[env.From] = new SkyLinkPeerInfo
                        {
                            Id = env.From,
                            Name = env.Name,
                            Platform = "macos",
                            Host = remoteIp,
                            Port = SyncPort,
                            LastSeen = DateTime.UtcNow
                        };
                    }

                    System.Windows.Application.Current?.Dispatcher.Invoke(() =>
                    {
                        PeersChanged?.Invoke();
                        ApplyIncomingPayload(env.Name, payload);
                    });
                }
                catch
                {
                    RecordAuthFailure(remoteIp);
                    System.Windows.Application.Current?.Dispatcher.Invoke(() =>
                        StatusChanged?.Invoke("Nhận gói tin nhưng mã PIN 6 số chưa khớp với máy gửi."));
                }
            }
        }
        finally
        {
            _tcpSemaphore.Release();
        }
    }

    private void ApplyIncomingPayload(string senderName, SkyLinkPayloadDto payload)
    {
        switch (payload.Kind)
        {
            case "ping":
                StatusChanged?.Invoke($"Đã xác thực kết nối mã hoá với {senderName}!");
                break;

            case "text":
                if (string.IsNullOrEmpty(payload.Text) || payload.Hash == _lastAppliedRemoteHash) return;
                _lastAppliedRemoteHash = payload.Hash;
                _latestClipboardTextCache = payload.Text;
                try
                {
                    System.Windows.Clipboard.SetText(payload.Text);
                    StatusChanged?.Invoke($"📋 Đã nhận văn bản từ {senderName}");
                }
                catch { }
                break;

            case "image":
                if (string.IsNullOrEmpty(payload.DataB64) || payload.Hash == _lastAppliedRemoteHash) return;
                _lastAppliedRemoteHash = payload.Hash;
                try
                {
                    byte[] imgBytes = Convert.FromBase64String(payload.DataB64);
                    using var ms = new MemoryStream(imgBytes);
                    var bmp = new BitmapImage();
                    bmp.BeginInit();
                    bmp.CacheOption = BitmapCacheOption.OnLoad;
                    bmp.StreamSource = ms;
                    bmp.EndInit();
                    bmp.Freeze();
                    System.Windows.Clipboard.SetImage(bmp);
                    StatusChanged?.Invoke($"🖼 Đã nhận ảnh Clipboard từ {senderName}");
                }
                catch { }
                break;

            case "url":
                if (string.IsNullOrEmpty(payload.Text) || !IsSafeHandoffUrl(payload.Text)) return;
                if (AutoOpenHandoffLinks)
                {
                    try { Process.Start(new ProcessStartInfo(payload.Text.Trim()) { UseShellExecute = true }); } catch { }
                    StatusChanged?.Invoke($"🌐 Đã mở link Handoff từ {senderName}");
                }
                else
                {
                    try { System.Windows.Clipboard.SetText(payload.Text.Trim()); } catch { }
                    StatusChanged?.Invoke($"🌐 Nhận link Handoff từ {senderName} (đã chép Clipboard — bật tự mở nếu muốn)");
                }
                NotificationRequested?.Invoke($"Handoff từ {senderName}", payload.Text.Trim());
                break;

            case "file":
                if (string.IsNullOrEmpty(payload.Text) || string.IsNullOrEmpty(payload.DataB64)) return;
                try
                {
                    byte[] fileBytes = Convert.FromBase64String(payload.DataB64);
                    if (fileBytes.Length > MaxSyncBytes) return;
                    string safeName = SanitizeFileName(payload.Text);
                    string downloads = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
                    Directory.CreateDirectory(downloads);
                    string dest = SaveUniqueFileAtomic(downloads, safeName, fileBytes);
                    Process.Start("explorer.exe", $"/select,\"{dest}\"");
                    NotificationRequested?.Invoke("Đã nhận tệp SkyLink", Path.GetFileName(dest));
                    StatusChanged?.Invoke($"📥 Đã lưu '{Path.GetFileName(dest)}' vào thư mục Downloads!");
                }
                catch { }
                break;
        }
    }

    private static string SanitizeFileName(string raw)
    {
        var baseName = Path.GetFileName(raw.Replace('\\', '/').Replace("\0", ""));
        foreach (char c in Path.GetInvalidFileNameChars())
        {
            baseName = baseName.Replace(c, '_');
        }
        baseName = new string(baseName.Where(c => !char.IsControl(c)).ToArray()).Trim();
        if (string.IsNullOrEmpty(baseName) || baseName == "." || baseName == "..")
            return $"SkyDrop_{DateTimeOffset.UtcNow.ToUnixTimeSeconds()}.bin";
        return baseName;
    }

    private static string SaveUniqueFileAtomic(string dir, string safeName, byte[] data)
    {
        string stem = Path.GetFileNameWithoutExtension(safeName);
        string ext = Path.GetExtension(safeName);
        for (int attempt = 0; attempt < 50; attempt++)
        {
            string candidateName = attempt == 0 ? safeName : $"{stem}_{attempt}{ext}";
            string dest = Path.Combine(dir, candidateName);
            try
            {
                using var fs = new FileStream(dest, FileMode.CreateNew, FileAccess.Write, FileShare.None);
                fs.Write(data, 0, data.Length);
                return dest;
            }
            catch (IOException)
            {
                continue;
            }
        }
        string fallback = Path.Combine(dir, $"{stem}_{Guid.NewGuid():N}{ext}");
        using (var fs = new FileStream(fallback, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            fs.Write(data, 0, data.Length);
        }
        return fallback;
    }

    private static bool IsSensitiveClipboard()
    {
        try
        {
            if (System.Windows.Clipboard.ContainsData("ExcludeClipboardContentFromMonitorProcessing"))
                return true;
            if (System.Windows.Clipboard.ContainsData("CanIncludeInClipboardHistory"))
            {
                if (System.Windows.Clipboard.GetData("CanIncludeInClipboardHistory") is MemoryStream ms &&
                    ms.Length >= 4 && BitConverter.ToInt32(ms.ToArray(), 0) == 0)
                {
                    return true;
                }
            }
        }
        catch { }
        return false;
    }

    private IReadOnlyList<SkyLinkPeerInfo> GetVerifiedAutoSyncPeers() =>
        _peers.Values
            .Where(p => p.Id.StartsWith("manual-", StringComparison.Ordinal) || _verifiedPeerIds.ContainsKey(p.Id))
            .OrderByDescending(p => p.LastSeen)
            .ToList();

    private void CheckOutgoingClipboard()
    {
        if (!IsRunning) return;
        uint seq = GetClipboardSequenceNumber();
        if (seq == _lastClipboardSeq) return;
        _lastClipboardSeq = seq;

        try
        {
            if (IsSensitiveClipboard())
            {
                _latestClipboardTextCache = "";
                return;
            }
            var verifiedTargets = GetVerifiedAutoSyncPeers();
            if (System.Windows.Clipboard.ContainsText())
            {
                string txt = System.Windows.Clipboard.GetText();
                if (!string.IsNullOrEmpty(txt) && txt.Length <= 3 * 1024 * 1024)
                {
                    _latestClipboardTextCache = txt;
                    string hash = Sha256Hex(Encoding.UTF8.GetBytes(txt));
                    if (hash != _lastAppliedRemoteHash && hash != _lastSentHash && verifiedTargets.Count > 0)
                    {
                        _lastSentHash = hash;
                        _ = SendPayloadAsync(new SkyLinkPayloadDto { Kind = "text", Text = txt, Hash = hash }, verifiedTargets);
                    }
                }
            }
            else if (System.Windows.Clipboard.ContainsImage() && verifiedTargets.Count > 0)
            {
                var img = System.Windows.Clipboard.GetImage();
                if (img != null)
                {
                    var encoder = new PngBitmapEncoder();
                    encoder.Frames.Add(BitmapFrame.Create(img));
                    using var ms = new MemoryStream();
                    encoder.Save(ms);
                    byte[] png = ms.ToArray();
                    if (png.Length > 0 && png.Length <= 10 * 1024 * 1024)
                    {
                        string hash = Sha256Hex(png);
                        if (hash != _lastAppliedRemoteHash && hash != _lastSentHash)
                        {
                            _lastSentHash = hash;
                            _ = SendPayloadAsync(new SkyLinkPayloadDto
                            {
                                Kind = "image",
                                DataB64 = Convert.ToBase64String(png),
                                Hash = hash
                            }, verifiedTargets);
                        }
                    }
                }
            }
        }
        catch { }
    }

    private async Task SendPayloadAsync(SkyLinkPayloadDto payload, IEnumerable<SkyLinkPeerInfo> targets)
    {
        byte[] encrypted;
        try { encrypted = EncryptPayload(payload); }
        catch { return; }

        int len = encrypted.Length;
        byte[] framed = new byte[4 + len];
        framed[0] = (byte)((len >> 24) & 0xFF);
        framed[1] = (byte)((len >> 16) & 0xFF);
        framed[2] = (byte)((len >> 8) & 0xFF);
        framed[3] = (byte)(len & 0xFF);
        Buffer.BlockCopy(encrypted, 0, framed, 4, len);

        foreach (var peer in targets)
        {
            _ = Task.Run(async () =>
            {
                try
                {
                    using var tcp = new TcpClient();
                    using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(4));
                    await tcp.ConnectAsync(peer.Host, peer.Port, cts.Token);
                    using var stream = tcp.GetStream();
                    await stream.WriteAsync(framed, cts.Token);
                    await stream.FlushAsync(cts.Token);
                }
                catch { }
            });
        }
        await Task.CompletedTask;
    }

    // MARK: - Direct iPhone / iPad QR Web Portal (Zero App Install on iOS, Zero URLACL Admin Required)

    private void StartMobileWebPortal(CancellationToken token)
    {
        try
        {
            _portalListener = new TcpListener(IPAddress.Any, MobilePortalPort);
            _portalListener.Start();
            _ = Task.Run(async () =>
            {
                while (!token.IsCancellationRequested)
                {
                    try
                    {
                        var client = await _portalListener.AcceptTcpClientAsync(token);
                        _ = HandleMobileHttpClientAsync(client, token);
                    }
                    catch { if (token.IsCancellationRequested) break; }
                }
            }, token);
        }
        catch { }
    }

    private static bool ConstantTimeEquals(string a, string b)
    {
        byte[] ba = Encoding.UTF8.GetBytes(a);
        byte[] bb = Encoding.UTF8.GetBytes(b);
        return ba.Length == bb.Length && CryptographicOperations.FixedTimeEquals(ba, bb);
    }

    private static string? ExtractQueryParam(string rawTarget, string key)
    {
        int qIdx = rawTarget.IndexOf('?');
        if (qIdx < 0) return null;
        string query = rawTarget[(qIdx + 1)..];
        foreach (var pair in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            int eq = pair.IndexOf('=');
            if (eq <= 0) continue;
            string k = pair[..eq];
            if (string.Equals(k, key, StringComparison.Ordinal))
            {
                return Uri.UnescapeDataString(pair[(eq + 1)..]);
            }
        }
        return null;
    }

    private async Task HandleMobileHttpClientAsync(TcpClient client, CancellationToken token)
    {
        if (!_portalSemaphore.Wait(0))
        {
            try { client.Close(); } catch { }
            return;
        }
        try
        {
            using (client)
            {
                var remoteIp = (client.Client.RemoteEndPoint as IPEndPoint)?.Address.ToString() ?? "unknown";
                try
                {
                    using var connCts = CancellationTokenSource.CreateLinkedTokenSource(token);
                    connCts.CancelAfter(TimeSpan.FromSeconds(25));
                    using var stream = client.GetStream();

                    if (IsIpLockedOut(remoteIp))
                    {
                        await WriteHttpResponseAsync(stream, "429 Too Many Requests", "text/plain; charset=utf-8",
                            "Quá nhiều lần nhập sai mã xác thực. Vui lòng thử lại sau 60 giây.");
                        return;
                    }

                    // Read raw HTTP headers strictly in bytes (never StreamReader char-count vs Content-Length byte-count!)
                    using var headerBuf = new MemoryStream();
                    byte[] chunk = new byte[4096];
                    int headerEnd = -1;
                    byte[] leftover = Array.Empty<byte>();

                    while (headerEnd < 0)
                    {
                        int n = await stream.ReadAsync(chunk, connCts.Token);
                        if (n <= 0) return;
                        headerBuf.Write(chunk, 0, n);
                        if (headerBuf.Length > MaxHeaderBytes)
                        {
                            await WriteHttpResponseAsync(stream, "431 Request Header Fields Too Large", "text/plain; charset=utf-8", "Header quá lớn.");
                            return;
                        }
                        byte[] arr = headerBuf.ToArray();
                        for (int i = 0; i <= arr.Length - 4; i++)
                        {
                            if (arr[i] == '\r' && arr[i + 1] == '\n' && arr[i + 2] == '\r' && arr[i + 3] == '\n')
                            {
                                headerEnd = i;
                                int bodyStart = i + 4;
                                if (bodyStart < arr.Length)
                                {
                                    leftover = new byte[arr.Length - bodyStart];
                                    Buffer.BlockCopy(arr, bodyStart, leftover, 0, leftover.Length);
                                }
                                break;
                            }
                        }
                    }

                    string headerText = Encoding.UTF8.GetString(headerBuf.GetBuffer(), 0, headerEnd);
                    string[] lines = headerText.Split("\r\n");
                    if (lines.Length == 0) return;
                    string[] parts = lines[0].Split(' ');
                    if (parts.Length < 2) return;
                    string method = parts[0];
                    string rawTarget = parts[1];
                    string pathOnly = rawTarget.Split('?')[0];

                    int contentLength = 0;
                    string? headerToken = null;
                    string? originHeader = null;
                    string? hostHeader = null;
                    for (int i = 1; i < lines.Length; i++)
                    {
                        int colon = lines[i].IndexOf(':');
                        if (colon <= 0) continue;
                        string hk = lines[i][..colon].Trim();
                        string hv = lines[i][(colon + 1)..].Trim();
                        if (hk.Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                        {
                            if (!int.TryParse(hv, out contentLength) || contentLength < 0)
                            {
                                await WriteHttpResponseAsync(stream, "400 Bad Request", "text/plain; charset=utf-8", "Invalid Content-Length");
                                return;
                            }
                        }
                        else if (hk.Equals("X-SkyLink-Token", StringComparison.OrdinalIgnoreCase))
                        {
                            headerToken = hv;
                        }
                        else if (hk.Equals("Origin", StringComparison.OrdinalIgnoreCase))
                        {
                            originHeader = hv;
                        }
                        else if (hk.Equals("Host", StringComparison.OrdinalIgnoreCase))
                        {
                            hostHeader = hv;
                        }
                    }

                    string? providedToken = headerToken ?? ExtractQueryParam(rawTarget, "token");
                    if (string.IsNullOrEmpty(providedToken) || !ConstantTimeEquals(providedToken, _portalSessionToken))
                    {
                        RecordAuthFailure(remoteIp);
                        await WriteHttpResponseAsync(stream, "403 Forbidden", "text/plain; charset=utf-8",
                            "Sai mã xác thực SkyLink. Hãy quét lại mã QR mới nhất trên ứng dụng SkyMyMac Windows.");
                        return;
                    }
                    ClearAuthFailure(remoteIp);

                    if (method == "POST")
                    {
                        if (string.IsNullOrEmpty(headerToken) || !ConstantTimeEquals(headerToken, _portalSessionToken))
                        {
                            await WriteHttpResponseAsync(stream, "403 Forbidden", "text/plain; charset=utf-8", "Missing X-SkyLink-Token");
                            return;
                        }
                        if (!string.IsNullOrEmpty(originHeader) && !string.IsNullOrEmpty(hostHeader))
                        {
                            if (!Uri.TryCreate(originHeader, UriKind.Absolute, out var origUri) ||
                                !string.Equals(origUri.Authority, hostHeader, StringComparison.OrdinalIgnoreCase))
                            {
                                await WriteHttpResponseAsync(stream, "403 Forbidden", "text/plain; charset=utf-8", "Cross-origin POST blocked");
                                return;
                            }
                        }
                    }

                    if (method == "GET" && contentLength > 0)
                    {
                        await WriteHttpResponseAsync(stream, "400 Bad Request", "text/plain; charset=utf-8", "GET cannot have body");
                        return;
                    }

                    if (contentLength > MaxWireBytes)
                    {
                        await WriteHttpResponseAsync(stream, "413 Payload Too Large", "text/plain; charset=utf-8", "Payload quá giới hạn.");
                        return;
                    }

                    string body = "";
                    if (contentLength > 0)
                    {
                        using var bodyMs = new MemoryStream(Math.Min(contentLength, 65536));
                        int copied = Math.Min(leftover.Length, contentLength);
                        if (copied > 0) bodyMs.Write(leftover, 0, copied);
                        int remaining = contentLength - copied;
                        while (remaining > 0)
                        {
                            int toRead = Math.Min(chunk.Length, remaining);
                            int n = await stream.ReadAsync(chunk.AsMemory(0, toRead), connCts.Token);
                            if (n <= 0) return;
                            bodyMs.Write(chunk, 0, n);
                            remaining -= n;
                        }
                        body = Encoding.UTF8.GetString(bodyMs.ToArray());
                    }

                    if (method == "GET" && pathOnly == "/api/clip")
                    {
                        string clip = _latestClipboardTextCache;
                        if (Encoding.UTF8.GetByteCount(clip) > MaxPortalClipBytes)
                            clip = clip[..Math.Min(clip.Length, 256 * 1024)];
                        await WriteHttpResponseAsync(stream, "200 OK", "text/plain; charset=utf-8", clip);
                        return;
                    }

                    if (method == "POST" && pathOnly == "/api/push")
                    {
                        using var doc = JsonDocument.Parse(body);
                        string kind = doc.RootElement.TryGetProperty("kind", out var kEl) ? (kEl.GetString() ?? "text") : "text";
                        string text = doc.RootElement.TryGetProperty("text", out var tEl) ? (tEl.GetString() ?? "") : "";
                        string dataB64 = doc.RootElement.TryGetProperty("dataB64", out var dEl) ? (dEl.GetString() ?? "") : "";

                        System.Windows.Application.Current?.Dispatcher.Invoke(() =>
                        {
                            ApplyIncomingPayload("iPhone / iPad", new SkyLinkPayloadDto
                            {
                                Kind = kind,
                                Text = text,
                                DataB64 = dataB64,
                                Hash = Guid.NewGuid().ToString("N")
                            });
                        });
                        await WriteHttpResponseAsync(stream, "200 OK", "application/json", "{\"ok\":true}");
                        return;
                    }

                    await WriteHttpResponseAsync(stream, "200 OK", "text/html; charset=utf-8", BuildMobilePortalHtml(_portalSessionToken));
                }
                catch { }
            }
        }
        finally
        {
            _portalSemaphore.Release();
        }
    }

    private static async Task WriteHttpResponseAsync(NetworkStream stream, string status, string contentType, string body)
    {
        byte[] payload = Encoding.UTF8.GetBytes(body);
        string header = $"HTTP/1.1 {status}\r\nContent-Type: {contentType}\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'self' 'unsafe-inline'\r\nContent-Length: {payload.Length}\r\nConnection: close\r\n\r\n";
        byte[] hdrBytes = Encoding.ASCII.GetBytes(header);
        await stream.WriteAsync(hdrBytes);
        await stream.WriteAsync(payload);
    }

    private static string BuildMobilePortalHtml(string sessionToken) => $$$"""
<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1"/>
<title>SkyLink — iPhone ↔ Windows</title>
<style>
body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#11141A;color:#F2F4F7;margin:0;padding:18px}
.card{background:#1B202A;border:1px solid #2B3242;border-radius:14px;padding:16px;margin-bottom:14px}
h2{margin:0 0 6px;font-size:19px}
p{margin:0 0 12px;color:#98A2B3;font-size:13px}
textarea,input[type=text]{width:100%;box-sizing:border-box;background:#11141A;color:#fff;border:1px solid #364054;border-radius:10px;padding:10px;font-size:15px;margin-bottom:10px}
button{width:100%;background:#2A85FF;color:#fff;border:0;border-radius:10px;padding:12px;font-size:15px;font-weight:600;margin-bottom:8px}
button.sec{background:#272E3D}
#msg{color:#32D583;font-size:13px;min-height:18px;text-align:center}
</style>
</head>
<body>
<div class="card">
  <h2>⚡ SkyLink iPhone ↔ Windows</h2>
  <p>Copy–Paste 2 chiều, mở Link Handoff & bắn Ảnh/Tệp thẳng sang PC (không cần đăng nhập Apple ID).</p>
  <div id="msg"></div>
</div>
<div class="card">
  <textarea id="txt" rows="3" placeholder="Dán văn bản hoặc link web từ iPhone..."></textarea>
  <button onclick="sendText('text')">📋 Gửi vào Clipboard Windows</button>
  <button class="sec" onclick="sendText('url')">🌐 Gửi Link sang Windows (Handoff)</button>
  <button class="sec" onclick="pullWin()">📥 Lấy Clipboard mới nhất từ Windows</button>
</div>
<div class="card">
  <p>Gửi Ảnh hoặc Tệp (tối đa 15 MB) thẳng vào thư mục Downloads trên Windows:</p>
  <input type="file" id="f" onchange="sendFile()" style="color:#98A2B3"/>
</div>
<script>
const tok = "{{{sessionToken}}}";
const hdrs = {'X-SkyLink-Token': tok, 'Content-Type': 'application/json'};
const msg = (s) => document.getElementById('msg').textContent = s;
async function sendText(kind) {
  const t = document.getElementById('txt').value.trim();
  if (!t) return;
  const r = await fetch('/api/push', {method:'POST', headers: hdrs, body: JSON.stringify({kind, text: t})});
  msg(r.ok ? (kind === 'url' ? '✅ Đã gửi Link sang máy Windows!' : '✅ Đã chép vào Clipboard Windows!') : '⚠️ Lỗi xác thực hoặc vượt giới hạn.');
}
async function pullWin() {
  const r = await fetch('/api/clip', {headers: {'X-SkyLink-Token': tok}});
  if (!r.ok) { msg('⚠️ Không lấy được Clipboard.'); return; }
  const t = await r.text();
  document.getElementById('txt').value = t;
  try { await navigator.clipboard.writeText(t); msg('✅ Đã lấy & copy trên iPhone!'); }
  catch { msg('✅ Đã tải vào ô văn bản bên dưới — bấm giữ để Copy.'); }
}
function sendFile() {
  const file = document.getElementById('f').files[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = async () => {
    const b64 = reader.result.split(',')[1];
    const isImg = file.type.startsWith('image/');
    const r = await fetch('/api/push', {
      method:'POST',
      headers: hdrs,
      body: JSON.stringify({kind: isImg ? 'image' : 'file', text: file.name, dataB64: b64})
    });
    msg(r.ok ? (isImg ? '✅ Đã gửi ảnh thẳng vào Clipboard Windows!' : '✅ Đã lưu tệp vào Downloads trên Windows!') : '⚠️ Tệp quá lớn hoặc lỗi.');
  };
  reader.readAsDataURL(file);
}
</script>
</body>
</html>
""";

    private static async Task ReadExactAsync(NetworkStream stream, byte[] buffer, int count, CancellationToken token)
    {
        int offset = 0;
        while (offset < count)
        {
            int n = await stream.ReadAsync(buffer.AsMemory(offset, count - offset), token);
            if (n <= 0) throw new EndOfStreamException();
            offset += n;
        }
    }

    private static async Task<byte[]> ReadChunkedExactAsync(NetworkStream stream, int count, CancellationToken token)
    {
        using var ms = new MemoryStream(Math.Min(count, 65536));
        byte[] chunk = new byte[Math.Min(count, 65536)];
        int remaining = count;
        while (remaining > 0)
        {
            int n = await stream.ReadAsync(chunk.AsMemory(0, Math.Min(chunk.Length, remaining)), token);
            if (n <= 0) throw new EndOfStreamException();
            ms.Write(chunk, 0, n);
            remaining -= n;
        }
        return ms.ToArray();
    }

    private static string? GetLocalIPv4()
    {
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up ||
                ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
            foreach (var ua in ni.GetIPProperties().UnicastAddresses)
            {
                if (ua.Address.AddressFamily == AddressFamily.InterNetwork &&
                    !IPAddress.IsLoopback(ua.Address))
                {
                    string s = ua.Address.ToString();
                    if (!s.StartsWith("169.254.")) return s;
                }
            }
        }
        return null;
    }

    private static (string Id, string Pin) LoadOrCreateIdentity()
    {
        try
        {
            if (File.Exists(SettingsPath))
            {
                using var doc = JsonDocument.Parse(File.ReadAllText(SettingsPath));
                string id = doc.RootElement.GetProperty("id").GetString() ?? Guid.NewGuid().ToString();
                string pin = doc.RootElement.GetProperty("pin").GetString() ?? "123456";
                if (pin.Length == 6) return (id, pin);
            }
        }
        catch { }

        string newId = Guid.NewGuid().ToString();
        string newPin = RandomNumberGenerator.GetInt32(100000, 1000000).ToString();
        File.WriteAllText(SettingsPath, JsonSerializer.Serialize(new { id = newId, pin = newPin }));
        return (newId, newPin);
    }

    private void SaveIdentity()
    {
        try { File.WriteAllText(SettingsPath, JsonSerializer.Serialize(new { id = DeviceId, pin = PairingPin })); }
        catch { }
    }

    public void Dispose() => Stop();
}
