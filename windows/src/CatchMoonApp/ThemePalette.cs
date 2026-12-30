using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using Drawing = System.Drawing;
using WpfColor = System.Windows.Media.Color;
using WpfPoint = System.Windows.Point;
using WpfSize = System.Windows.Size;

namespace CatchMoonApp;

/// <summary>
/// CatchMoon signature Day / Night color palette with frozen WPF brushes.
/// </summary>
public sealed class ThemePalette
{
    public bool Dark { get; }

    public WpfColor BgColor { get; }
    public WpfColor SurfaceColor { get; }
    public WpfColor TextColor { get; }
    public WpfColor SubColor { get; }
    public WpfColor BrandColor { get; }
    public WpfColor SolidColor { get; }
    public WpfColor SoftColor { get; }
    public WpfColor LineColor { get; }
    public WpfColor PencilColor { get; }

    public SolidColorBrush Bg { get; }
    public SolidColorBrush FloatingBg { get; }
    public SolidColorBrush Surface { get; }
    public SolidColorBrush Text { get; }
    public SolidColorBrush Sub { get; }
    public SolidColorBrush Brand { get; }
    public SolidColorBrush Solid { get; }
    public SolidColorBrush Soft { get; }
    public SolidColorBrush Line { get; }
    public SolidColorBrush Pencil { get; }
    public SolidColorBrush HighlightBorder { get; }
    public SolidColorBrush White { get; }

    public Drawing.Color WebViewBackgroundColor => Drawing.Color.FromArgb(255, BgColor.R, BgColor.G, BgColor.B);

    private ThemePalette(
        bool dark,
        uint bg,
        uint surface,
        uint text,
        uint sub,
        uint brand,
        uint solid,
        uint soft,
        uint line,
        uint pencil)
    {
        Dark = dark;
        BgColor = FromHex(bg);
        SurfaceColor = FromHex(surface);
        TextColor = FromHex(text);
        SubColor = FromHex(sub);
        BrandColor = FromHex(brand);
        SolidColor = FromHex(solid);
        SoftColor = FromHex(soft);
        LineColor = FromHex(line);
        PencilColor = FromHex(pencil);

        Bg = FreezeBrush(BgColor);
        FloatingBg = FreezeBrush(WpfColor.FromArgb(245, BgColor.R, BgColor.G, BgColor.B));
        Surface = FreezeBrush(SurfaceColor);
        Text = FreezeBrush(TextColor);
        Sub = FreezeBrush(SubColor);
        Brand = FreezeBrush(BrandColor);
        Solid = FreezeBrush(SolidColor);
        Soft = FreezeBrush(SoftColor);
        Line = FreezeBrush(LineColor);
        Pencil = FreezeBrush(PencilColor);
        HighlightBorder = FreezeBrush(WpfColor.FromArgb(153, SolidColor.R, SolidColor.G, SolidColor.B));
        White = FreezeBrush(Colors.White);
    }

    public static ThemePalette Light { get; } = new(
        dark: false,
        bg: 0xFBF7F1,
        surface: 0xFFFDFA,
        text: 0x493332,
        sub: 0x785F5B,
        brand: 0xA04E54,
        solid: 0xA95156,
        soft: 0xF9E5DF,
        line: 0xEEE2D9,
        pencil: 0xEAB59D);

    public static ThemePalette Night { get; } = new(
        dark: true,
        bg: 0x221E29,
        surface: 0x302B37,
        text: 0xFBEDDF,
        sub: 0xD4BAB7,
        brand: 0xF1ACAA,
        solid: 0xA45360,
        soft: 0x513942,
        line: 0x473C4B,
        pencil: 0xB285AC);

    public static ThemePalette For(bool dark) => dark ? Night : Light;

    private static WpfColor FromHex(uint hex)
    {
        byte r = (byte)((hex >> 16) & 0xFF);
        byte g = (byte)((hex >> 8) & 0xFF);
        byte b = (byte)(hex & 0xFF);
        return WpfColor.FromRgb(r, g, b);
    }

    private static SolidColorBrush FreezeBrush(WpfColor color)
    {
        var brush = new SolidColorBrush(color);
        brush.Freeze();
        return brush;
    }
}

/// <summary>
/// Win32 Desktop Window Manager (DWM) interop for Windows 10/11 immersive dark mode,
/// seamless titlebar coloring, and rounded window corners.
/// </summary>
public static class DwmHelper
{
    private const int DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1 = 19;
    private const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
    private const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
    private const int DWMWA_CAPTION_COLOR = 35;
    private const int DWMWA_TEXT_COLOR = 36;

    private const int DWMWCP_ROUND = 2;
    private const int DWMWCP_ROUNDSMALL = 3;

    [DllImport("dwmapi.dll", PreserveSig = true)]
    private static extern int DwmSetWindowAttribute(
        IntPtr hwnd,
        int dwAttribute,
        ref int pvAttribute,
        int cbAttribute);

    public static void ApplyTitleBarTheme(Window window, bool dark)
    {
        try
        {
            IntPtr hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero)
            {
                return;
            }

            int useDark = dark ? 1 : 0;
            int hr = DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, ref useDark, sizeof(int));
            if (hr != 0)
            {
                _ = DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1, ref useDark, sizeof(int));
            }

            ThemePalette palette = ThemePalette.For(dark);
            int captionColor = ToColorRef(palette.BgColor);
            int textColor = ToColorRef(palette.TextColor);

            _ = DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, ref captionColor, sizeof(int));
            _ = DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, ref textColor, sizeof(int));
        }
        catch
        {
            // Ignore on Windows builds where DWM attributes are unsupported.
        }
    }

    public static void ApplyRoundedCorners(Window window, bool small = false)
    {
        try
        {
            IntPtr hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero)
            {
                return;
            }

            int preference = small ? DWMWCP_ROUNDSMALL : DWMWCP_ROUND;
            _ = DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, ref preference, sizeof(int));
        }
        catch
        {
            // Ignore on Windows 10 builds where DWMWA_WINDOW_CORNER_PREFERENCE is unavailable.
        }
    }

    private static int ToColorRef(WpfColor color) => color.R | (color.G << 8) | (color.B << 16);
}

/// <summary>
/// Generates smooth circular progress ring geometries for Pomodoro displays.
/// </summary>
public static class ArcGeometryHelper
{
    public static Geometry CreateProgressArc(double centerX, double centerY, double radius, double progress)
    {
        double clamped = Math.Clamp(progress, 0.0, 1.0);
        if (clamped <= 0.0001 || radius <= 0.0)
        {
            return Geometry.Empty;
        }

        if (clamped >= 0.9995)
        {
            var fullCircle = new EllipseGeometry(new WpfPoint(centerX, centerY), radius, radius);
            fullCircle.Freeze();
            return fullCircle;
        }

        var startPoint = new WpfPoint(centerX, centerY - radius);
        double angleRad = -Math.PI / 2.0 + clamped * 2.0 * Math.PI;
        var endPoint = new WpfPoint(
            centerX + radius * Math.Cos(angleRad),
            centerY + radius * Math.Sin(angleRad));

        bool isLargeArc = clamped > 0.5;
        var segment = new ArcSegment(
            endPoint,
            new WpfSize(radius, radius),
            rotationAngle: 0.0,
            isLargeArc: isLargeArc,
            sweepDirection: SweepDirection.Clockwise,
            isStroked: true);

        var figure = new PathFigure(startPoint, new PathSegment[] { segment }, closed: false);
        var geometry = new PathGeometry(new[] { figure });
        geometry.Freeze();
        return geometry;
    }
}
