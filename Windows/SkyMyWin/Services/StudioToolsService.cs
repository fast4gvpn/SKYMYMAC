using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace SkyMyWin.Services;

/// <summary>
/// Studio tools for Windows: Interactive Screen OCR (Windows.Media.Ocr), Screen Color Picker (#HEX), Image Compressor/JPG Converter, and Temp Cleaner.
/// </summary>
public static class StudioToolsService
{
    public static async Task<string> CaptureAndOcrScreenRegionAsync()
    {
        using Bitmap? fullScreen = CaptureVirtualScreen(out Rect virtualBounds);
        if (fullScreen == null) return "";

        Rect? selected = PickScreenRegionOverlay(virtualBounds, "Kéo chuột chọn vùng cần Bóc chữ OCR (ESC để huỷ)");
        if (selected == null || selected.Value.Width < 8 || selected.Value.Height < 8)
            return "";

        var r = selected.Value;
        int cropX = Math.Max(0, (int)(r.X - virtualBounds.X));
        int cropY = Math.Max(0, (int)(r.Y - virtualBounds.Y));
        int cropW = Math.Min(fullScreen.Width - cropX, (int)r.Width);
        int cropH = Math.Min(fullScreen.Height - cropY, (int)r.Height);
        if (cropW <= 4 || cropH <= 4) return "";

        string tmpImg = Path.Combine(Path.GetTempPath(), $"skymymac_ocr_{Guid.NewGuid():N}.png");
        using (var cropped = fullScreen.Clone(new Rectangle(cropX, cropY, cropW, cropH), System.Drawing.Imaging.PixelFormat.Format32bppArgb))
        {
            cropped.Save(tmpImg, ImageFormat.Png);
        }

        try
        {
            string text = await RunWindowsNativeOcrPowerShellAsync(tmpImg);
            if (!string.IsNullOrWhiteSpace(text))
            {
                System.Windows.Clipboard.SetText(text.Trim());
            }
            return text.Trim();
        }
        finally
        {
            try { if (File.Exists(tmpImg)) File.Delete(tmpImg); } catch { }
        }
    }

    public static string? PickScreenHexColor()
    {
        using Bitmap? fullScreen = CaptureVirtualScreen(out Rect virtualBounds);
        if (fullScreen == null) return null;

        System.Windows.Point? pt = PickScreenPointOverlay(virtualBounds, "Bấm chuột trái vào điểm bất kỳ để chấm mã màu #HEX (ESC để huỷ)");
        if (pt == null) return null;

        int px = Math.Clamp((int)(pt.Value.X - virtualBounds.X), 0, fullScreen.Width - 1);
        int py = Math.Clamp((int)(pt.Value.Y - virtualBounds.Y), 0, fullScreen.Height - 1);
        System.Drawing.Color c = fullScreen.GetPixel(px, py);
        string hex = $"#{c.R:X2}{c.G:X2}{c.B:X2}";
        System.Windows.Clipboard.SetText(hex);
        return hex;
    }

    public static Bitmap? CaptureRegionBitmap(string hint = "Kéo chuột chọn vùng cần Chụp & Chú thích (ESC để huỷ)")
    {
        using Bitmap? fullScreen = CaptureVirtualScreen(out Rect virtualBounds);
        if (fullScreen == null) return null;

        Rect? selected = PickScreenRegionOverlay(virtualBounds, hint);
        if (selected == null || selected.Value.Width < 8 || selected.Value.Height < 8)
            return null;

        var r = selected.Value;
        int cropX = Math.Max(0, (int)(r.X - virtualBounds.X));
        int cropY = Math.Max(0, (int)(r.Y - virtualBounds.Y));
        int cropW = Math.Min(fullScreen.Width - cropX, (int)r.Width);
        int cropH = Math.Min(fullScreen.Height - cropY, (int)r.Height);
        if (cropW <= 4 || cropH <= 4) return null;

        return fullScreen.Clone(new System.Drawing.Rectangle(cropX, cropY, cropW, cropH), System.Drawing.Imaging.PixelFormat.Format32bppArgb);
    }

    /// <summary>
    /// Converts or compresses arbitrary dropped files (mode: "jpg", "png", "compress", "zip").
    /// </summary>
    public static string ProcessDroppedFiles(string[] files, string mode)
    {
        if (files == null || files.Length == 0) return "Chưa có tệp nào.";
        string[] imgExts = { ".png", ".jpg", ".jpeg", ".bmp", ".webp", ".gif", ".tiff" };

        if (mode == "zip")
        {
            try
            {
                string first = files[0];
                string dir = Path.GetDirectoryName(first) ?? Environment.GetFolderPath(Environment.SpecialFolder.Desktop);
                string baseName = files.Length == 1
                    ? Path.GetFileNameWithoutExtension(first)
                    : $"SkyMyMac_Archive_{DateTime.Now:HHmmss}";
                string zipPath = Path.Combine(dir, $"{baseName}.zip");
                if (File.Exists(zipPath))
                    zipPath = Path.Combine(dir, $"{baseName}_{DateTime.Now:HHmmss}.zip");

                using (var archive = ZipFile.Open(zipPath, ZipArchiveMode.Create))
                {
                    foreach (var item in files)
                    {
                        if (File.Exists(item))
                        {
                            archive.CreateEntryFromFile(item, Path.GetFileName(item), CompressionLevel.Optimal);
                        }
                        else if (Directory.Exists(item))
                        {
                            string rootName = Path.GetFileName(item);
                            foreach (var f in Directory.EnumerateFiles(item, "*", SearchOption.AllDirectories))
                            {
                                string rel = Path.Combine(rootName, Path.GetRelativePath(item, f));
                                archive.CreateEntryFromFile(f, rel, CompressionLevel.Optimal);
                            }
                        }
                    }
                }
                return $"Đã nén {files.Length} mục → {Path.GetFileName(zipPath)}";
            }
            catch (Exception ex)
            {
                return $"Lỗi nén ZIP: {ex.Message}";
            }
        }

        int okCount = 0;
        long savedBytes = 0;
        long quality = mode == "compress" ? 68L : 90L;
        var jpgCodec = ImageCodecInfo.GetImageEncoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid);
        using var encParams = new EncoderParameters(1);
        encParams.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);

        foreach (var file in files)
        {
            if (!File.Exists(file)) continue;
            string ext = Path.GetExtension(file).ToLowerInvariant();
            if (!imgExts.Contains(ext)) continue;

            try
            {
                long origLen = new FileInfo(file).Length;
                string dir = Path.GetDirectoryName(file)!;
                string stem = Path.GetFileNameWithoutExtension(file);

                using var img = System.Drawing.Image.FromFile(file);
                if (mode == "png")
                {
                    string outPath = Path.Combine(dir, $"{stem}_converted.png");
                    img.Save(outPath, ImageFormat.Png);
                }
                else
                {
                    string suffix = mode == "compress" ? "_compressed.jpg" : "_converted.jpg";
                    string outPath = Path.Combine(dir, stem + suffix);
                    using var rgb = new Bitmap(img.Width, img.Height, System.Drawing.Imaging.PixelFormat.Format24bppRgb);
                    using (var g = Graphics.FromImage(rgb))
                    {
                        g.Clear(System.Drawing.Color.White);
                        g.DrawImage(img, 0, 0, img.Width, img.Height);
                    }
                    rgb.Save(outPath, jpgCodec, encParams);
                    long newLen = new FileInfo(outPath).Length;
                    if (origLen > newLen) savedBytes += (origLen - newLen);
                }
                okCount++;
            }
            catch { }
        }

        if (okCount == 0) return "Chỉ hỗ trợ ảnh (PNG/JPG/BMP/GIF) cho chế độ này.";
        return mode == "compress"
            ? $"Đã nén {okCount} ảnh (giảm {savedBytes / 1024.0:F0} KB)"
            : $"Đã chuyển đổi {okCount} ảnh sang {mode.ToUpperInvariant()}";
    }

    private static readonly string[] VideoExts = { ".mp4", ".mov", ".m4v", ".mkv", ".webm", ".avi" };

    public static bool IsVideoFile(string path) =>
        VideoExts.Contains(Path.GetExtension(path).ToLowerInvariant());

    public static async Task<string> ProcessVideoDroppedFileAsync(string videoPath, string mode)
    {
        if (!File.Exists(videoPath)) return "Không tìm thấy tệp video.";
        string dir = Path.GetDirectoryName(videoPath) ?? Environment.GetFolderPath(Environment.SpecialFolder.Desktop);
        string stem = Path.GetFileNameWithoutExtension(videoPath);

        string outPath;
        string args;
        if (mode == "vid_gif")
        {
            outPath = Path.Combine(dir, $"{stem}.gif");
            args = $"-y -t 10 -i \"{videoPath}\" -vf \"fps=10,scale=520:-1:flags=lanczos\" \"{outPath}\"";
        }
        else if (mode == "vid_audio")
        {
            outPath = Path.Combine(dir, $"{stem}_audio.mp3");
            args = $"-y -i \"{videoPath}\" -vn -c:a libmp3lame -q:a 2 \"{outPath}\"";
        }
        else
        {
            outPath = Path.Combine(dir, $"{stem}_compressed.mp4");
            args = $"-y -i \"{videoPath}\" -vf \"scale='min(1280,iw)':-2\" -c:v libx264 -crf 26 -preset veryfast -c:a aac -b:a 128k \"{outPath}\"";
        }

        try
        {
            var psi = new ProcessStartInfo("ffmpeg", args)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardError = true,
                RedirectStandardOutput = true
            };
            using var proc = Process.Start(psi);
            if (proc == null) return "Không thể khởi chạy ffmpeg.";
            await proc.WaitForExitAsync();
            if (proc.ExitCode == 0 && File.Exists(outPath))
            {
                double mb = new FileInfo(outPath).Length / (1024.0 * 1024.0);
                return $"Xong: {Path.GetFileName(outPath)} ({mb:F1} MB)";
            }
            return "Xử lý video thất bại (kiểm tra định dạng tệp).";
        }
        catch
        {
            return "Cần cài ffmpeg trên Windows (chạy: winget install Gyan.FFmpeg) để nén Video / GIF / MP3.";
        }
    }

    public static string CompressOrConvertImages(bool convertOnlyToJpg)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Title = convertOnlyToJpg ? "Chọn ảnh cần đổi sang JPG" : "Chọn ảnh cần nén giảm ~70% dung lượng",
            Filter = "Tệp hình ảnh|*.png;*.jpg;*.jpeg;*.bmp;*.tiff;*.gif",
            Multiselect = true
        };
        if (dlg.ShowDialog() != true || dlg.FileNames.Length == 0) return "";

        long savedBytes = 0;
        int okCount = 0;
        long quality = convertOnlyToJpg ? 90L : 68L;
        var jpgCodec = ImageCodecInfo.GetImageDecoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid);
        using var encParams = new EncoderParameters(1);
        encParams.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);

        foreach (var file in dlg.FileNames)
        {
            try
            {
                long origLen = new FileInfo(file).Length;
                string suffix = convertOnlyToJpg ? "_converted.jpg" : "_compressed.jpg";
                string outPath = Path.Combine(
                    Path.GetDirectoryName(file)!,
                    Path.GetFileNameWithoutExtension(file) + suffix);

                using var img = System.Drawing.Image.FromFile(file);
                using var rgb = new Bitmap(img.Width, img.Height, System.Drawing.Imaging.PixelFormat.Format24bppRgb);
                using (var g = Graphics.FromImage(rgb))
                {
                    g.Clear(System.Drawing.Color.White);
                    g.DrawImage(img, 0, 0, img.Width, img.Height);
                }
                rgb.Save(outPath, jpgCodec, encParams);
                long newLen = new FileInfo(outPath).Length;
                if (origLen > newLen) savedBytes += (origLen - newLen);
                okCount++;
            }
            catch { }
        }

        return okCount == 0
            ? "Không xử lý được ảnh nào."
            : $"Đã xử lý {okCount} ảnh (tiết kiệm {savedBytes / 1024.0:F0} KB)!";
    }

    public static string CleanWindowsTempJunk()
    {
        long freed = 0;
        int deleted = 0;
        string tempDir = Path.GetTempPath();
        try
        {
            foreach (var f in Directory.EnumerateFiles(tempDir, "*", SearchOption.AllDirectories))
            {
                try
                {
                    var fi = new FileInfo(f);
                    if (fi.LastWriteTimeUtc > DateTime.UtcNow.AddMinutes(-15)) continue;
                    long len = fi.Length;
                    fi.Delete();
                    freed += len;
                    deleted++;
                }
                catch { }
            }
        }
        catch { }
        return $"Đã dọn {deleted:N0} tệp rác tạm Windows, giải phóng {freed / (1024.0 * 1024.0):F1} MB!";
    }

    private static Bitmap? CaptureVirtualScreen(out Rect bounds)
    {
        var vs = System.Windows.Forms.SystemInformation.VirtualScreen;
        bounds = new Rect(vs.Left, vs.Top, vs.Width, vs.Height);
        try
        {
            var bmp = new Bitmap(vs.Width, vs.Height, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
            using var g = Graphics.FromImage(bmp);
            g.CopyFromScreen(vs.Left, vs.Top, 0, 0, vs.Size, CopyPixelOperation.SourceCopy);
            return bmp;
        }
        catch { return null; }
    }

    private static Rect? PickScreenRegionOverlay(Rect bounds, string hint)
    {
        Rect? result = null;
        var win = new Window
        {
            WindowStyle = WindowStyle.None,
            AllowsTransparency = true,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(75, 0, 0, 0)),
            Topmost = true,
            ShowInTaskbar = false,
            Cursor = System.Windows.Input.Cursors.Cross,
            Left = bounds.Left,
            Top = bounds.Top,
            Width = bounds.Width,
            Height = bounds.Height
        };

        var canvas = new Canvas();
        var label = new TextBlock
        {
            Text = hint,
            Foreground = System.Windows.Media.Brushes.White,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(200, 17, 20, 26)),
            Padding = new Thickness(14, 7, 14, 7),
            FontSize = 14,
            FontWeight = FontWeights.SemiBold
        };
        Canvas.SetLeft(label, 30);
        Canvas.SetTop(label, 30);
        canvas.Children.Add(label);

        var rectBox = new System.Windows.Shapes.Rectangle
        {
            Stroke = new SolidColorBrush(System.Windows.Media.Color.FromRgb(42, 133, 255)),
            StrokeThickness = 2,
            Fill = new SolidColorBrush(System.Windows.Media.Color.FromArgb(40, 42, 133, 255)),
            Visibility = Visibility.Collapsed
        };
        canvas.Children.Add(rectBox);
        win.Content = canvas;

        System.Windows.Point? start = null;
        win.KeyDown += (_, e) => { if (e.Key == Key.Escape) win.Close(); };
        win.MouseLeftButtonDown += (_, e) =>
        {
            start = e.GetPosition(canvas);
            rectBox.Visibility = Visibility.Visible;
            win.CaptureMouse();
        };
        win.MouseMove += (_, e) =>
        {
            if (start == null) return;
            var cur = e.GetPosition(canvas);
            double x = Math.Min(start.Value.X, cur.X);
            double y = Math.Min(start.Value.Y, cur.Y);
            rectBox.Width = Math.Abs(cur.X - start.Value.X);
            rectBox.Height = Math.Abs(cur.Y - start.Value.Y);
            Canvas.SetLeft(rectBox, x);
            Canvas.SetTop(rectBox, y);
        };
        win.MouseLeftButtonUp += (_, e) =>
        {
            if (start == null) return;
            win.ReleaseMouseCapture();
            var end = e.GetPosition(canvas);
            result = new Rect(
                bounds.Left + Math.Min(start.Value.X, end.X),
                bounds.Top + Math.Min(start.Value.Y, end.Y),
                Math.Abs(end.X - start.Value.X),
                Math.Abs(end.Y - start.Value.Y));
            win.Close();
        };

        win.ShowDialog();
        return result;
    }

    private static System.Windows.Point? PickScreenPointOverlay(Rect bounds, string hint)
    {
        System.Windows.Point? picked = null;
        var win = new Window
        {
            WindowStyle = WindowStyle.None,
            AllowsTransparency = true,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(20, 0, 0, 0)),
            Topmost = true,
            ShowInTaskbar = false,
            Cursor = System.Windows.Input.Cursors.Cross,
            Left = bounds.Left,
            Top = bounds.Top,
            Width = bounds.Width,
            Height = bounds.Height
        };
        var canvas = new Canvas();
        var label = new TextBlock
        {
            Text = hint,
            Foreground = System.Windows.Media.Brushes.White,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(210, 17, 20, 26)),
            Padding = new Thickness(14, 7, 14, 7),
            FontSize = 14,
            FontWeight = FontWeights.SemiBold
        };
        Canvas.SetLeft(label, 30);
        Canvas.SetTop(label, 30);
        canvas.Children.Add(label);
        win.Content = canvas;

        win.KeyDown += (_, e) => { if (e.Key == Key.Escape) win.Close(); };
        win.MouseLeftButtonDown += (_, e) =>
        {
            var pos = e.GetPosition(canvas);
            picked = new System.Windows.Point(bounds.Left + pos.X, bounds.Top + pos.Y);
            win.Close();
        };
        win.ShowDialog();
        return picked;
    }

    private static async Task<string> RunWindowsNativeOcrPowerShellAsync(string imagePath)
    {
        string escaped = imagePath.Replace("'", "''");
        string ps = $$"""
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($WinRtTask, $ResultType) {
    $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
    $netTask = $asTask.Invoke($null, @($WinRtTask))
    $netTask.Wait(-1) | Out-Null
    $netTask.Result
}
[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime] | Out-Null
[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics,ContentType=WindowsRuntime] | Out-Null
[Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime] | Out-Null
$file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync('{{escaped}}')) ([Windows.Storage.StorageFile])
$stream = Await ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
$decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
$bitmap = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $engine) {
    $lang = New-Object Windows.Globalization.Language('en-US')
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
}
$res = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
Write-Output $res.Text
""";
        string scriptFile = Path.Combine(Path.GetTempPath(), $"skymymac_ocr_run_{Guid.NewGuid():N}.ps1");
        await File.WriteAllTextAsync(scriptFile, ps, Encoding.UTF8);
        try
        {
            var psi = new ProcessStartInfo("powershell.exe", $"-NoProfile -ExecutionPolicy Bypass -File \"{scriptFile}\"")
            {
                RedirectStandardOutput = true,
                StandardOutputEncoding = Encoding.UTF8,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var proc = Process.Start(psi);
            if (proc == null) return "";
            string output = await proc.StandardOutput.ReadToEndAsync();
            await proc.WaitForExitAsync();
            return output;
        }
        finally
        {
            try { if (File.Exists(scriptFile)) File.Delete(scriptFile); } catch { }
        }
    }
}
