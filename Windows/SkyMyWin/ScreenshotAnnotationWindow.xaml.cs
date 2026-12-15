using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace SkyMyWin;

public sealed class WinAnnotationItem
{
    public string Tool { get; set; } = "arrow";
    public System.Drawing.Color Color { get; set; } = System.Drawing.Color.FromArgb(239, 68, 68);
    public float LineWidth { get; set; } = 3.5f;
    public List<System.Windows.Point> Points { get; set; } = new();
    public string Text { get; set; } = "";
}

public partial class ScreenshotAnnotationWindow : Window
{
    private readonly Bitmap _sourceBitmap;
    private readonly List<WinAnnotationItem> _items = new();
    private WinAnnotationItem? _activeItem;
    private string _currentTool = "arrow";
    private System.Drawing.Color _currentColor = System.Drawing.Color.FromArgb(239, 68, 68);

    public ScreenshotAnnotationWindow(Bitmap capturedBitmap)
    {
        InitializeComponent();
        _sourceBitmap = capturedBitmap;

        var src = ConvertBitmapToImageSource(_sourceBitmap);
        ImgScreenshot.Source = src;
        OverlayCanvas.Width = _sourceBitmap.Width;
        OverlayCanvas.Height = _sourceBitmap.Height;

        Width = Math.Clamp(_sourceBitmap.Width + 60, 680, 1240);
        Height = Math.Clamp(_sourceBitmap.Height + 130, 460, 820);

        Closed += (_, _) => _sourceBitmap.Dispose();
    }

    private static BitmapImage ConvertBitmapToImageSource(Bitmap bmp)
    {
        using var ms = new MemoryStream();
        bmp.Save(ms, ImageFormat.Png);
        ms.Position = 0;
        var img = new BitmapImage();
        img.BeginInit();
        img.CacheOption = BitmapCacheOption.OnLoad;
        img.StreamSource = ms;
        img.EndInit();
        img.Freeze();
        return img;
    }

    private void Tool_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not System.Windows.Controls.Button btn || btn.Tag is not string tool) return;
        _currentTool = tool;
        var activeBg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(10, 132, 255));
        var idleBg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(39, 43, 52));
        System.Windows.Controls.Button[] btns = { ToolArrow, ToolRect, ToolPen, ToolText, ToolBlur };
        foreach (var b in btns)
        {
            bool sel = string.Equals(b.Tag?.ToString(), tool, StringComparison.Ordinal);
            b.Background = sel ? activeBg : idleBg;
            b.Foreground = sel ? System.Windows.Media.Brushes.White : new SolidColorBrush(System.Windows.Media.Color.FromRgb(228, 231, 236));
        }
        TextInputBar.Visibility = tool == "text" ? Visibility.Visible : Visibility.Collapsed;
    }

    private void Color_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is string hex)
        {
            var wc = (System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString(hex);
            _currentColor = System.Drawing.Color.FromArgb(wc.A, wc.R, wc.G, wc.B);
        }
    }

    private void Canvas_MouseDown(object sender, MouseButtonEventArgs e)
    {
        var pt = e.GetPosition(OverlayCanvas);
        if (_currentTool == "text")
        {
            string txt = TxtNoteContent.Text.Trim();
            if (string.IsNullOrEmpty(txt)) txt = "Chú thích";
            _items.Add(new WinAnnotationItem
            {
                Tool = "text",
                Color = _currentColor,
                Points = new List<System.Windows.Point> { pt },
                Text = txt
            });
            RedrawOverlay();
            return;
        }

        _activeItem = new WinAnnotationItem
        {
            Tool = _currentTool,
            Color = _currentColor,
            LineWidth = 3.5f,
            Points = new List<System.Windows.Point> { pt, pt }
        };
        OverlayCanvas.CaptureMouse();
        RedrawOverlay();
    }

    private void Canvas_MouseMove(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (_activeItem == null) return;
        var pt = e.GetPosition(OverlayCanvas);
        if (_activeItem.Tool == "pen")
            _activeItem.Points.Add(pt);
        else if (_activeItem.Points.Count >= 2)
            _activeItem.Points[1] = pt;
        RedrawOverlay();
    }

    private void Canvas_MouseUp(object sender, MouseButtonEventArgs e)
    {
        if (_activeItem == null) return;
        OverlayCanvas.ReleaseMouseCapture();
        _items.Add(_activeItem);
        _activeItem = null;
        RedrawOverlay();
    }

    private void BtnUndo_Click(object sender, RoutedEventArgs e)
    {
        if (_items.Count > 0)
        {
            _items.RemoveAt(_items.Count - 1);
            RedrawOverlay();
        }
    }

    private void RedrawOverlay()
    {
        OverlayCanvas.Children.Clear();
        IEnumerable<WinAnnotationItem> all = _activeItem != null ? _items.Append(_activeItem) : _items;
        foreach (var item in all)
        {
            var wColor = System.Windows.Media.Color.FromArgb(item.Color.A, item.Color.R, item.Color.G, item.Color.B);
            var brush = new SolidColorBrush(wColor);

            if (item.Tool == "pen" && item.Points.Count > 1)
            {
                var poly = new Polyline
                {
                    Stroke = brush,
                    StrokeThickness = item.LineWidth,
                    StrokeLineJoin = PenLineJoin.Round,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                };
                foreach (var p in item.Points) poly.Points.Add(p);
                OverlayCanvas.Children.Add(poly);
            }
            else if ((item.Tool == "rect" || item.Tool == "blur") && item.Points.Count >= 2)
            {
                var p0 = item.Points[0];
                var p1 = item.Points[1];
                var rect = new System.Windows.Shapes.Rectangle
                {
                    Width = Math.Abs(p1.X - p0.X),
                    Height = Math.Abs(p1.Y - p0.Y),
                    Stroke = item.Tool == "blur" ? new SolidColorBrush(System.Windows.Media.Color.FromRgb(124, 212, 253)) : brush,
                    StrokeThickness = item.Tool == "blur" ? 1.5 : item.LineWidth,
                    StrokeDashArray = item.Tool == "blur" ? new DoubleCollection { 4, 3 } : null,
                    Fill = item.Tool == "blur" ? new SolidColorBrush(System.Windows.Media.Color.FromArgb(140, 20, 22, 28)) : System.Windows.Media.Brushes.Transparent
                };
                Canvas.SetLeft(rect, Math.Min(p0.X, p1.X));
                Canvas.SetTop(rect, Math.Min(p0.Y, p1.Y));
                OverlayCanvas.Children.Add(rect);
            }
            else if (item.Tool == "arrow" && item.Points.Count >= 2)
            {
                var p0 = item.Points[0];
                var p1 = item.Points[1];
                OverlayCanvas.Children.Add(new Line
                {
                    X1 = p0.X, Y1 = p0.Y, X2 = p1.X, Y2 = p1.Y,
                    Stroke = brush, StrokeThickness = item.LineWidth,
                    StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round
                });
                double angle = Math.Atan2(p1.Y - p0.Y, p1.X - p0.X);
                double headLen = 14;
                var h1 = new System.Windows.Point(p1.X - headLen * Math.Cos(angle - 0.45), p1.Y - headLen * Math.Sin(angle - 0.45));
                var h2 = new System.Windows.Point(p1.X - headLen * Math.Cos(angle + 0.45), p1.Y - headLen * Math.Sin(angle + 0.45));
                OverlayCanvas.Children.Add(new Line { X1 = p1.X, Y1 = p1.Y, X2 = h1.X, Y2 = h1.Y, Stroke = brush, StrokeThickness = item.LineWidth });
                OverlayCanvas.Children.Add(new Line { X1 = p1.X, Y1 = p1.Y, X2 = h2.X, Y2 = h2.Y, Stroke = brush, StrokeThickness = item.LineWidth });
            }
            else if (item.Tool == "text" && item.Points.Count >= 1)
            {
                var tb = new TextBlock
                {
                    Text = item.Text,
                    Foreground = brush,
                    FontSize = 18,
                    FontWeight = FontWeights.Bold,
                    Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(130, 0, 0, 0)),
                    Padding = new Thickness(5, 2, 5, 2)
                };
                Canvas.SetLeft(tb, item.Points[0].X);
                Canvas.SetTop(tb, item.Points[0].Y);
                OverlayCanvas.Children.Add(tb);
            }
        }
    }

    private Bitmap RenderFinalBitmap()
    {
        var output = new Bitmap(_sourceBitmap);

        // Pass 1: Real Mosaic/Pixelate Blur directly on pixels
        foreach (var item in _items.Where(i => i.Tool == "blur" && i.Points.Count >= 2))
        {
            int x0 = Math.Clamp((int)Math.Min(item.Points[0].X, item.Points[1].X), 0, output.Width - 1);
            int y0 = Math.Clamp((int)Math.Min(item.Points[0].Y, item.Points[1].Y), 0, output.Height - 1);
            int x1 = Math.Clamp((int)Math.Max(item.Points[0].X, item.Points[1].X), 0, output.Width);
            int y1 = Math.Clamp((int)Math.Max(item.Points[0].Y, item.Points[1].Y), 0, output.Height);
            ApplyMosaicBlur(output, x0, y0, x1 - x0, y1 - y0, blockSize: 12);
        }

        // Pass 2: Vector annotations (pen, rect, arrow, text)
        using var g = Graphics.FromImage(output);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;

        foreach (var item in _items.Where(i => i.Tool != "blur"))
        {
            using var pen = new System.Drawing.Pen(item.Color, item.LineWidth)
            {
                StartCap = LineCap.Round,
                EndCap = LineCap.Round,
                LineJoin = LineJoin.Round
            };

            if (item.Tool == "pen" && item.Points.Count > 1)
            {
                var pts = item.Points.Select(p => new PointF((float)p.X, (float)p.Y)).ToArray();
                g.DrawLines(pen, pts);
            }
            else if (item.Tool == "rect" && item.Points.Count >= 2)
            {
                float x = (float)Math.Min(item.Points[0].X, item.Points[1].X);
                float y = (float)Math.Min(item.Points[0].Y, item.Points[1].Y);
                float w = (float)Math.Abs(item.Points[1].X - item.Points[0].X);
                float h = (float)Math.Abs(item.Points[1].Y - item.Points[0].Y);
                g.DrawRectangle(pen, x, y, w, h);
            }
            else if (item.Tool == "arrow" && item.Points.Count >= 2)
            {
                var p0 = item.Points[0];
                var p1 = item.Points[1];
                g.DrawLine(pen, (float)p0.X, (float)p0.Y, (float)p1.X, (float)p1.Y);
                double angle = Math.Atan2(p1.Y - p0.Y, p1.X - p0.X);
                double headLen = 14;
                g.DrawLine(pen, (float)p1.X, (float)p1.Y, (float)(p1.X - headLen * Math.Cos(angle - 0.45)), (float)(p1.Y - headLen * Math.Sin(angle - 0.45)));
                g.DrawLine(pen, (float)p1.X, (float)p1.Y, (float)(p1.X - headLen * Math.Cos(angle + 0.45)), (float)(p1.Y - headLen * Math.Sin(angle + 0.45)));
            }
            else if (item.Tool == "text" && item.Points.Count >= 1)
            {
                using var font = new Font("Segoe UI", 16f, System.Drawing.FontStyle.Bold);
                using var bgBrush = new SolidBrush(System.Drawing.Color.FromArgb(145, 0, 0, 0));
                using var fgBrush = new SolidBrush(item.Color);
                var size = g.MeasureString(item.Text, font);
                var loc = new PointF((float)item.Points[0].X, (float)item.Points[0].Y);
                g.FillRectangle(bgBrush, loc.X - 3, loc.Y - 2, size.Width + 6, size.Height + 4);
                g.DrawString(item.Text, font, fgBrush, loc);
            }
        }
        return output;
    }

    private static void ApplyMosaicBlur(Bitmap bmp, int startX, int startY, int width, int height, int blockSize)
    {
        if (width <= 1 || height <= 1) return;
        for (int y = startY; y < startY + height; y += blockSize)
        {
            for (int x = startX; x < startX + width; x += blockSize)
            {
                int bxEnd = Math.Min(x + blockSize, startX + width);
                int byEnd = Math.Min(y + blockSize, startY + height);
                long r = 0, g = 0, b = 0, cnt = 0;
                for (int py = y; py < byEnd; py++)
                {
                    for (int px = x; px < bxEnd; px++)
                    {
                        var c = bmp.GetPixel(px, py);
                        r += c.R; g += c.G; b += c.B; cnt++;
                    }
                }
                if (cnt == 0) continue;
                var avg = System.Drawing.Color.FromArgb(255, (int)(r / cnt), (int)(g / cnt), (int)(b / cnt));
                for (int py = y; py < byEnd; py++)
                    for (int px = x; px < bxEnd; px++)
                        bmp.SetPixel(px, py, avg);
            }
        }
    }

    private void BtnCopy_Click(object sender, RoutedEventArgs e)
    {
        using var rendered = RenderFinalBitmap();
        System.Windows.Clipboard.SetImage(ConvertBitmapToImageSource(rendered));
        Close();
    }

    private void BtnSave_Click(object sender, RoutedEventArgs e)
    {
        using var rendered = RenderFinalBitmap();
        string downloads = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
        Directory.CreateDirectory(downloads);
        string outPath = System.IO.Path.Combine(downloads, $"SkyMyMac_Shot_{DateTime.Now:yyyyMMdd_HHmmss}.png");
        rendered.Save(outPath, ImageFormat.Png);
        System.Windows.MessageBox.Show($"Đã lưu ảnh chú thích tại:\n{outPath}", "SkyMyMac v2.0", MessageBoxButton.OK, MessageBoxImage.Information);
    }
}
