using System.Data;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace SkyMyWin.Services;

public sealed class SkyAiSettingsModel
{
    public string Provider { get; set; } = "gemini"; // gemini | openai | ollama | custom
    [JsonIgnore] public string ApiKey { get; set; } = "";
    public string? ApiKeyProtected { get; set; }
    // Legacy plaintext migration only (cleared on save)
    [JsonPropertyName("ApiKey")] public string? LegacyPlainApiKey { get; set; }
    public string Model { get; set; } = "gemini-3.5-flash-lite";
    public string Endpoint { get; set; } = "https://generativelanguage.googleapis.com/v1beta";
}

/// <summary>
/// Hybrid Pro AI Engine for Windows:
/// Tier 1 (0ms Offline): Local Windows commands (RAM trim, DNS flush, Power Plan, Timer, Display Sleep, Math)
/// Tier 2 (Multimodal Cloud/Local): Google Gemini (Free Key), OpenAI ChatGPT, Ollama Local, Custom API + Screen Vision.
/// </summary>
public sealed class SkyAiService
{
    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    private const byte VK_CONTROL = 0x11;
    private const byte VK_V = 0x56;
    private const uint KEYEVENTF_KEYUP = 0x0002;

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(35) };
    private static readonly string StorePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac", "skyai.json");

    private static string BuildSystemPrompt()
    {
        var now = DateTime.Now;
        var tz = TimeZoneInfo.Local;
        var offset = tz.GetUtcOffset(now);
        string sign = offset.TotalMinutes >= 0 ? "+" : "-";
        string clockLine = $"Thời gian thực hiện tại trên máy người dùng: {now:dddd, dd/MM/yyyy HH:mm} (Múi giờ: {tz.DisplayName}, GMT{sign}{Math.Abs(offset.Hours)}).";
        return clockLine + " " +
            "Luôn sử dụng chính xác ngày/tháng/năm và giờ thực tế này khi trả lời câu hỏi về hôm nay hoặc thời gian hiện tại — không dùng mốc huấn luyện cũ. " +
            "Bạn là SkyAI — trợ lý tích hợp trên Dynamic Island của SkyMyMac Windows. " +
            "Trả lời ngắn gọn, súc tích, đúng trọng tâm bằng Tiếng Việt (trừ khi người dùng yêu cầu ngôn ngữ khác).";
    }

    public SkyAiSettingsModel Settings { get; private set; } = new();

    public bool HasConfiguredAi =>
        string.Equals(Settings.Provider, "ollama", StringComparison.OrdinalIgnoreCase)
        || !string.IsNullOrWhiteSpace(Settings.ApiKey);

    public SkyAiService()
    {
        LoadSettings();
    }

    private static readonly byte[] DpapiEntropy = Encoding.UTF8.GetBytes("SkyMyMac-SkyAI-DPAPI-v1");

    public void LoadSettings()
    {
        try
        {
            if (File.Exists(StorePath))
            {
                var loaded = JsonSerializer.Deserialize<SkyAiSettingsModel>(File.ReadAllText(StorePath));
                if (loaded != null)
                {
                    if (string.Equals(loaded.Provider, "gemini", StringComparison.OrdinalIgnoreCase)
                        && (string.IsNullOrWhiteSpace(loaded.Model) || loaded.Model == "gemini-2.5-flash" || loaded.Model == "gemini-2.0-flash"))
                    {
                        loaded.Model = "gemini-3.5-flash-lite";
                    }
                    bool needsMigration = false;
                    if (!string.IsNullOrWhiteSpace(loaded.ApiKeyProtected))
                    {
                        try
                        {
                            byte[] enc = Convert.FromBase64String(loaded.ApiKeyProtected);
                            byte[] dec = ProtectedData.Unprotect(enc, DpapiEntropy, DataProtectionScope.CurrentUser);
                            loaded.ApiKey = Encoding.UTF8.GetString(dec);
                        }
                        catch { loaded.ApiKey = ""; }
                    }
                    else if (!string.IsNullOrWhiteSpace(loaded.LegacyPlainApiKey))
                    {
                        loaded.ApiKey = loaded.LegacyPlainApiKey.Trim();
                        needsMigration = true;
                    }
                    loaded.LegacyPlainApiKey = null;
                    Settings = loaded;
                    if (needsMigration) SaveSettings(Settings.Provider, Settings.ApiKey, Settings.Model, Settings.Endpoint);
                }
            }
        }
        catch { }
    }

    public void SaveSettings(string provider, string apiKey, string model, string endpoint)
    {
        Settings.Provider = string.IsNullOrWhiteSpace(provider) ? "gemini" : provider.Trim().ToLowerInvariant();
        Settings.ApiKey = (apiKey ?? "").Trim();
        Settings.LegacyPlainApiKey = null;
        if (!string.IsNullOrEmpty(Settings.ApiKey))
        {
            try
            {
                byte[] enc = ProtectedData.Protect(Encoding.UTF8.GetBytes(Settings.ApiKey), DpapiEntropy, DataProtectionScope.CurrentUser);
                Settings.ApiKeyProtected = Convert.ToBase64String(enc);
            }
            catch { Settings.ApiKeyProtected = null; }
        }
        else
        {
            Settings.ApiKeyProtected = null;
        }
        Settings.Model = string.IsNullOrWhiteSpace(model) ? DefaultModelFor(Settings.Provider) : model.Trim();
        Settings.Endpoint = string.IsNullOrWhiteSpace(endpoint) ? DefaultEndpointFor(Settings.Provider) : endpoint.Trim();
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(StorePath)!);
            File.WriteAllText(StorePath, JsonSerializer.Serialize(Settings));
        }
        catch { }
    }

    public static string DefaultModelFor(string provider) => provider.ToLowerInvariant() switch
    {
        "openai" => "gpt-4o-mini",
        "ollama" => "llama3.2",
        "custom" => "deepseek-chat",
        _ => "gemini-3.5-flash-lite"
    };

    public static string DefaultEndpointFor(string provider) => provider.ToLowerInvariant() switch
    {
        "openai" => "https://api.openai.com/v1/chat/completions",
        "ollama" => "http://127.0.0.1:11434/api/chat",
        "custom" => "https://api.deepseek.com/chat/completions",
        _ => "https://generativelanguage.googleapis.com/v1beta"
    };

    public string? TryExecuteLocalCommand(string raw, Action<int>? onStartTimer = null)
    {
        string lower = (raw ?? "").Trim().ToLowerInvariant();
        if (string.IsNullOrEmpty(lower)) return null;
        // Do not hijack informational questions ("làm sao để dọn rác?", "how to ...")
        if (lower.EndsWith('?') || lower.Contains("làm sao") || lower.Contains("cách ") || lower.Contains("hướng dẫn") || lower.Contains("how to"))
            return null;

        var numMatch = Regex.Match(lower, @"\d+");
        int? firstNum = numMatch.Success && int.TryParse(numMatch.Value, out int n) ? n : null;

        if (lower.Contains("giải phóng ram") || lower.Contains("tối ưu ram") || lower.Contains("clean ram"))
        {
            var (trimmed, mb) = StartupAndCleanerService.OptimizeRamWorkingSet();
            return $"⚡ Đã giải phóng {mb:F0} MB RAM từ {trimmed} tiến trình!";
        }
        if (lower.Contains("pomodoro"))
        {
            onStartTimer?.Invoke(25);
            return "🍅 Đã bắt đầu phiên Pomodoro 25 phút trên SkyIsland!";
        }
        if ((lower.Contains("hẹn giờ") || lower.Contains("hen gio") || lower.Contains("timer")) && firstNum is >= 1 and <= 240)
        {
            onStartTimer?.Invoke(firstNum.Value);
            return $"⏱ Đã đặt đếm ngược {firstNum.Value} phút trên SkyIsland.";
        }
        if (lower.Contains("hiệu năng cao") || lower.Contains("high performance"))
        {
            SystemMonitorService.SetPowerPlan("high");
            return "⚡ Đã chuyển sang Power Plan Hiệu năng cao.";
        }
        if (lower.Contains("tiết kiệm pin") || lower.Contains("power saver"))
        {
            SystemMonitorService.SetPowerPlan("saver");
            return "🔋 Đã chuyển sang chế độ Tiết kiệm pin.";
        }
        if (lower.Contains("làm sạch dns") || lower.Contains("flush dns"))
        {
            StartupAndCleanerService.FlushDns();
            return "🌐 Đã làm sạch bộ nhớ đệm DNS.";
        }
        if (lower.Contains("tắt màn hình") || lower.Contains("sleep display"))
        {
            StartupAndCleanerService.SleepDisplay();
            return "🌙 Đang tắt màn hình...";
        }
        if (lower.Contains("tắt mic") || lower.Contains("tắt tiếng") || lower.Contains("mute"))
        {
            StartupAndCleanerService.ToggleMicMuteKey();
            return "🔇 Đã chuyển trạng thái âm lượng.";
        }
        if (lower.Contains("dọn rác") || lower.Contains("quét rác"))
        {
            var (cnt, freed) = StartupAndCleanerService.CleanExtendedJunk(true, true, true, false, false, false);
            return $"🧹 Đã dọn {cnt:N0} tệp rác, giải phóng {freed / (1024.0 * 1024):F1} MB!";
        }

        // Fast local calculator
        string? calc = TryEvaluateMath(raw ?? "");
        if (calc != null) return $"{raw?.Trim()} = {calc}";
        return null;
    }

    private static string? TryEvaluateMath(string expr)
    {
        string cleaned = expr.Trim().Replace("×", "*").Replace("÷", "/").Replace(",", ".");
        if (!Regex.IsMatch(cleaned, @"^[0-9\.\+\-\*/\(\)\s]+$")) return null;
        if (!cleaned.Any(c => "+-*/".Contains(c)) || !cleaned.Any(char.IsDigit)) return null;
        try
        {
            var dt = new DataTable();
            object? val = dt.Compute(cleaned, "");
            return val != null ? Convert.ToDouble(val).ToString("0.####") : null;
        }
        catch { return null; }
    }

    public static byte[]? CapturePrimaryScreenJpegBytes(int maxDim = 1280)
    {
        try
        {
            var bounds = System.Windows.Forms.Screen.PrimaryScreen?.Bounds
                ?? new System.Drawing.Rectangle(0, 0, 1920, 1080);
            using var full = new Bitmap(bounds.Width, bounds.Height, System.Drawing.Imaging.PixelFormat.Format24bppRgb);
            using (var g = Graphics.FromImage(full))
                g.CopyFromScreen(bounds.Left, bounds.Top, 0, 0, bounds.Size, CopyPixelOperation.SourceCopy);

            double scale = Math.Min(1.0, (double)maxDim / Math.Max(full.Width, full.Height));
            int dstW = Math.Max(1, (int)(full.Width * scale));
            int dstH = Math.Max(1, (int)(full.Height * scale));
            using var resized = new Bitmap(dstW, dstH, System.Drawing.Imaging.PixelFormat.Format24bppRgb);
            using (var g = Graphics.FromImage(resized))
            {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(full, 0, 0, dstW, dstH);
            }

            var codec = ImageCodecInfo.GetImageEncoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid);
            using var enc = new EncoderParameters(1);
            enc.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 72L);
            using var ms = new MemoryStream();
            resized.Save(ms, codec, enc);
            return ms.ToArray();
        }
        catch { return null; }
    }

    public async Task<string> AskAsync(string prompt, byte[]? imageJpeg = null)
    {
        string prov = Settings.Provider.ToLowerInvariant();
        string model = string.IsNullOrWhiteSpace(Settings.Model) ? DefaultModelFor(prov) : Settings.Model;
        string endpoint = string.IsNullOrWhiteSpace(Settings.Endpoint) ? DefaultEndpointFor(prov) : Settings.Endpoint;

        if (prov == "gemini")
            return await CallGeminiWithAutoFallbackAsync(Settings.ApiKey, model, endpoint, prompt, imageJpeg);
        if (prov == "ollama")
            return await CallOllamaAsync(model, endpoint, prompt, imageJpeg);
        return await CallOpenAiCompatibleAsync(Settings.ApiKey, model, endpoint, prompt, imageJpeg);
    }

    private async Task<string> CallGeminiWithAutoFallbackAsync(string apiKey, string model, string baseUrl, string prompt, byte[]? imageJpeg)
    {
        try
        {
            return await CallGeminiAsync(apiKey, model, baseUrl, prompt, imageJpeg);
        }
        catch (Exception firstEx)
        {
            string msgLower = firstEx.Message.ToLowerInvariant();
            bool modelRetired = msgLower.Contains("no longer available")
                || msgLower.Contains("not found")
                || msgLower.Contains("not supported")
                || msgLower.Contains("deprecated")
                || msgLower.Contains("404");
            if (!modelRetired) throw;

            var candidates = new List<string>();
            var suggested = Regex.Match(firstEx.Message, @"use\s+models/([a-zA-Z0-9._-]+)", RegexOptions.IgnoreCase);
            if (suggested.Success) candidates.Add(suggested.Groups[1].Value.TrimEnd('.', ',', ';'));
            foreach (var fb in new[] { "gemini-3.5-flash-lite", "gemini-2.5-flash-lite", "gemini-flash-latest" })
            {
                if (!string.Equals(fb, model, StringComparison.OrdinalIgnoreCase) && !candidates.Contains(fb))
                    candidates.Add(fb);
            }
            Exception last = firstEx;
            foreach (var cand in candidates)
            {
                try
                {
                    string reply = await CallGeminiAsync(apiKey, cand, baseUrl, prompt, imageJpeg);
                    SaveSettings(Settings.Provider, Settings.ApiKey, cand, Settings.Endpoint);
                    return reply;
                }
                catch (Exception ex) { last = ex; }
            }
            throw last;
        }
    }

    private static bool IsAllowedEndpoint(string endpoint, bool allowLocalHttp)
    {
        if (!Uri.TryCreate(endpoint, UriKind.Absolute, out var uri)) return false;
        if (string.Equals(uri.Scheme, "https", StringComparison.OrdinalIgnoreCase)) return true;
        if (allowLocalHttp && string.Equals(uri.Scheme, "http", StringComparison.OrdinalIgnoreCase) &&
            (uri.IsLoopback || string.Equals(uri.Host, "localhost", StringComparison.OrdinalIgnoreCase)))
            return true;
        return false;
    }

    private static async Task<string> CallGeminiAsync(string apiKey, string model, string baseUrl, string prompt, byte[]? imageJpeg)
    {
        string trimmed = baseUrl.TrimEnd('/');
        string cleanModel = model.StartsWith("models/", StringComparison.OrdinalIgnoreCase) ? model[7..] : model;
        string url = $"{trimmed}/models/{Uri.EscapeDataString(cleanModel)}:generateContent";
        if (!IsAllowedEndpoint(url, allowLocalHttp: false))
            throw new Exception("URL Gemini phải sử dụng HTTPS hợp lệ.");

        var parts = new List<object> { new { text = prompt } };
        if (imageJpeg != null && imageJpeg.Length > 0)
        {
            parts.Add(new
            {
                inline_data = new
                {
                    mime_type = "image/jpeg",
                    data = Convert.ToBase64String(imageJpeg)
                }
            });
        }

        var payload = new
        {
            system_instruction = new { parts = new[] { new { text = BuildSystemPrompt() } } },
            contents = new[] { new { role = "user", parts } },
            generationConfig = new { temperature = 0.4, maxOutputTokens = 850 }
        };
        using var req = new HttpRequestMessage(HttpMethod.Post, url);
        req.Content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json");
        req.Headers.Add("x-goog-api-key", apiKey);
        using var resp = await Http.SendAsync(req);
        string body = await resp.Content.ReadAsStringAsync();
        if (!resp.IsSuccessStatusCode)
            throw new Exception($"Gemini HTTP {(int)resp.StatusCode}: {ExtractApiError(body)}");

        using var doc = JsonDocument.Parse(body);
        var sb = new StringBuilder();
        if (doc.RootElement.TryGetProperty("candidates", out var candidates) && candidates.GetArrayLength() > 0 &&
            candidates[0].TryGetProperty("content", out var contentEl) &&
            contentEl.TryGetProperty("parts", out var respParts))
        {
            foreach (var p in respParts.EnumerateArray())
            {
                if (p.TryGetProperty("text", out var t)) sb.Append(t.GetString());
            }
        }
        return sb.Length > 0 ? sb.ToString().Trim() : "AI không trả về nội dung (có thể bị bộ lọc an toàn chặn).";
    }

    private static async Task<string> CallOpenAiCompatibleAsync(string apiKey, string model, string endpoint, string prompt, byte[]? imageJpeg)
    {
        if (!IsAllowedEndpoint(endpoint, allowLocalHttp: false))
            throw new Exception("Endpoint API phải sử dụng HTTPS hợp lệ.");
        object userContent = imageJpeg != null && imageJpeg.Length > 0
            ? new object[]
            {
                new { type = "text", text = prompt },
                new { type = "image_url", image_url = new { url = "data:image/jpeg;base64," + Convert.ToBase64String(imageJpeg) } }
            }
            : prompt;

        var payload = new
        {
            model,
            temperature = 0.4,
            max_tokens = 850,
            messages = new object[]
            {
                new { role = "system", content = BuildSystemPrompt() },
                new { role = "user", content = userContent }
            }
        };
        using var req = new HttpRequestMessage(HttpMethod.Post, endpoint);
        req.Content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json");
        if (!string.IsNullOrWhiteSpace(apiKey))
            req.Headers.Add("Authorization", $"Bearer {apiKey}");

        using var resp = await Http.SendAsync(req);
        string body = await resp.Content.ReadAsStringAsync();
        if (!resp.IsSuccessStatusCode)
            throw new Exception($"AI HTTP {(int)resp.StatusCode}: {ExtractApiError(body)}");

        using var doc = JsonDocument.Parse(body);
        if (doc.RootElement.TryGetProperty("choices", out var choices) && choices.GetArrayLength() > 0 &&
            choices[0].TryGetProperty("message", out var msgEl) &&
            msgEl.TryGetProperty("content", out var contentEl))
        {
            return contentEl.GetString()?.Trim() ?? "";
        }
        return "";
    }

    private static async Task<string> CallOllamaAsync(string model, string endpoint, string prompt, byte[]? imageJpeg)
    {
        if (!IsAllowedEndpoint(endpoint, allowLocalHttp: true))
            throw new Exception("URL Ollama phải là localhost hoặc HTTPS.");
        var userMsg = new Dictionary<string, object> { ["role"] = "user", ["content"] = prompt };
        if (imageJpeg != null && imageJpeg.Length > 0)
            userMsg["images"] = new[] { Convert.ToBase64String(imageJpeg) };

        var payload = new
        {
            model,
            stream = false,
            messages = new object[]
            {
                new Dictionary<string, object> { ["role"] = "system", ["content"] = BuildSystemPrompt() },
                userMsg
            }
        };
        using var content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json");
        using var resp = await Http.PostAsync(endpoint, content);
        string body = await resp.Content.ReadAsStringAsync();
        if (!resp.IsSuccessStatusCode)
            throw new Exception($"Ollama HTTP {(int)resp.StatusCode}");

        using var doc = JsonDocument.Parse(body);
        if (doc.RootElement.TryGetProperty("message", out var msgEl) &&
            msgEl.TryGetProperty("content", out var contentEl))
        {
            return contentEl.GetString()?.Trim() ?? "";
        }
        return "";
    }

    private static string ExtractApiError(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.TryGetProperty("error", out var err) && err.TryGetProperty("message", out var msg))
                return msg.GetString() ?? json[..Math.Min(120, json.Length)];
        }
        catch { }
        return json[..Math.Min(120, json.Length)];
    }

    public static void PasteTextToForegroundWindow(string text)
    {
        if (string.IsNullOrEmpty(text)) return;
        try { System.Windows.Clipboard.SetText(text); } catch { }
        Task.Delay(140).ContinueWith(_ =>
        {
            keybd_event(VK_CONTROL, 0, 0, UIntPtr.Zero);
            keybd_event(VK_V, 0, 0, UIntPtr.Zero);
            keybd_event(VK_V, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
            keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        });
    }

    public static void OpenWebChatGpt(string prompt)
    {
        try
        {
            if (!string.IsNullOrWhiteSpace(prompt)) System.Windows.Clipboard.SetText(prompt);
            string q = Uri.EscapeDataString(prompt.Length > 1200 ? prompt[..1200] : prompt);
            Process.Start(new ProcessStartInfo($"https://chatgpt.com/?q={q}") { UseShellExecute = true });
        }
        catch { }
    }

    public static void OpenFreeGeminiKeyPage()
    {
        try { Process.Start(new ProcessStartInfo("https://aistudio.google.com/apikey") { UseShellExecute = true }); } catch { }
    }
}
