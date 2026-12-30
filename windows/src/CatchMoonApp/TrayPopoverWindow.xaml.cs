using System.ComponentModel;
using System.Windows;
using System.Windows.Media;
using CatchMoonCore;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;
using WpfPoint = System.Windows.Point;

namespace CatchMoonApp;

public partial class TrayPopoverWindow : Window
{
    private static readonly Geometry PlayIconGeo = Geometry.Parse("M8,5 L8,19 L19,12 Z");
    private static readonly Geometry PauseIconGeo = Geometry.Parse("M6,5 L10,5 L10,19 L6,19 Z M14,5 L18,5 L18,19 L14,19 Z");

    private static readonly Geometry FlameModeGeo = Geometry.Parse("M12,2 C12,2 17,7.5 17,13 A5,5 0 0 1 7,13 C7,10.5 8.5,8 10,6.5 C10,8.5 11.2,9.5 12,9.5 C12.8,9.5 13,8 12,2 Z");
    private static readonly Geometry CupModeGeo = Geometry.Parse("M4,8 L16,8 L16,15 A4,4 0 0 1 12,19 L8,19 A4,4 0 0 1 4,15 Z M16,10 L18,10 A2,2 0 0 1 18,14 L16,14");
    private static readonly Geometry MoonModeGeo = Geometry.Parse("M21,12.79 A9,9 0 1 1 11.21,3 A7,7 0 0 0 21,12.79 Z");
    private static readonly Geometry SunIconGeo = Geometry.Parse("M12,7 A5,5 0 1 0 12,17 A5,5 0 1 0 12,7 Z M12,1 L12,3 M12,21 L12,23 M4.22,4.22 L5.64,5.64 M18.36,18.36 L19.78,19.78 M1,12 L3,12 M21,12 L23,12 M4.22,19.78 L5.64,18.36 M18.36,5.64 L19.78,4.22");

    private static readonly Geometry SparkleGeo = Geometry.Parse("M12,2 L14.5,9.5 L22,12 L14.5,14.5 L12,22 L9.5,14.5 L2,12 L9.5,9.5 Z");
    private static readonly Geometry CheckGeo = Geometry.Parse("M20,6 L9,17 L4,12");

    private readonly DesktopController _controller;
    private DateTime _lastDeactivatedUtc = DateTime.MinValue;

    public TrayPopoverWindow(DesktopController controller)
    {
        _controller = controller;
        InitializeComponent();

        _controller.SnapshotChanged += OnSnapshotChanged;
        _controller.ThemeChanged += ApplyTheme;
        _controller.FloatingVisibilityChanged += OnFloatingVisibilityChanged;

        SourceInitialized += (_, _) => DwmHelper.ApplyRoundedCorners(this);
        Deactivated += OnWindowDeactivated;

        Render(_controller.Snapshot, _controller.IsDark);
    }

    public void ToggleNearTray(Drawing.Point? cursorScreenPx = null)
    {
        if (IsVisible)
        {
            Hide();
            return;
        }

        // Prevent immediate reopen when tray click triggered Deactivated milliseconds earlier.
        if ((DateTime.UtcNow - _lastDeactivatedUtc).TotalMilliseconds < 250)
        {
            return;
        }

        Render(_controller.Snapshot, _controller.IsDark);

        // Show first (offscreen opacity if needed) or measure, then snap above taskbar cleanly.
        Show();
        UpdateLayout();
        PositionNearTaskbar(cursorScreenPx);
        Activate();
    }

    private void PositionNearTaskbar(Drawing.Point? cursorScreenPx)
    {
        Drawing.Point anchorPx = cursorScreenPx ?? Forms.Control.MousePosition;
        Forms.Screen screen = Forms.Screen.FromPoint(anchorPx);
        Drawing.Rectangle workPx = screen.WorkingArea;

        Matrix toDip = Matrix.Identity;
        PresentationSource? source = PresentationSource.FromVisual(this);
        if (source?.CompositionTarget is not null)
        {
            toDip = source.CompositionTarget.TransformFromDevice;
        }

        WpfPoint workTopLeft = toDip.Transform(new WpfPoint(workPx.Left, workPx.Top));
        WpfPoint workBottomRight = toDip.Transform(new WpfPoint(workPx.Right, workPx.Bottom));
        WpfPoint cursorDip = toDip.Transform(new WpfPoint(anchorPx.X, anchorPx.Y));

        double w = ActualWidth > 0 ? ActualWidth : Width;
        double h = ActualHeight > 0 ? ActualHeight : 430;

        double preferredLeft = cursorScreenPx.HasValue
            ? cursorDip.X - (w / 2.0)
            : workBottomRight.X - w - 12.0;

        double minLeft = workTopLeft.X + 8.0;
        double maxLeft = Math.Max(minLeft, workBottomRight.X - w - 8.0);
        double left = Math.Clamp(preferredLeft, minLeft, maxLeft);

        double preferredTop = workBottomRight.Y - h - 8.0;
        double minTop = workTopLeft.Y + 8.0;
        double maxTop = Math.Max(minTop, workBottomRight.Y - h - 8.0);
        double top = Math.Clamp(preferredTop, minTop, maxTop);

        Left = left;
        Top = top;
    }

    public void ApplyTheme(bool dark)
    {
        Render(_controller.Snapshot, dark);
    }

    private void OnSnapshotChanged(DesktopSnapshot snapshot, bool dark)
    {
        Render(snapshot, dark);
    }

    private void OnFloatingVisibilityChanged(bool _)
    {
        Render(_controller.Snapshot, _controller.IsDark);
    }

    private void Render(DesktopSnapshot snap, bool dark)
    {
        ThemePalette palette = ThemePalette.For(dark);

        // Containers & borders
        RootBorder.Background = palette.Bg;
        RootBorder.BorderBrush = palette.Line;
        PomodoroCard.Background = palette.Surface;
        PomodoroCard.BorderBrush = palette.Line;
        SummaryCard.Background = palette.Surface;
        SummaryCard.BorderBrush = palette.Line;

        // Header
        HeaderMoonIcon.Fill = palette.Brand;
        HeaderTitleText.Foreground = palette.Text;
        ExamPillBorder.Background = palette.Soft;
        ExamBadgeText.Foreground = palette.Brand;
        if (snap.DaysUntilExam > 0)
        {
            ExamBadgeText.Text = $"距 {snap.ExamYear} 考研 {snap.DaysUntilExam} 天";
        }
        else if (snap.DaysUntilExam == 0)
        {
            ExamBadgeText.Text = $"{snap.ExamYear} 今日开考";
        }
        else
        {
            ExamBadgeText.Text = $"{snap.ExamYear} 考研已结束";
        }

        // Pomodoro ring & clock
        RingTrack.Stroke = palette.Line;
        RingProgressArc.Stroke = palette.Solid;
        RingProgressArc.Data = ArcGeometryHelper.CreateProgressArc(29.0, 29.0, 23.5, (double)snap.TimerProgress);

        if (snap.TimerMode == 1)
        {
            ModeIconPath.Data = CupModeGeo;
            ModeIconPath.Fill = null;
            ModeIconPath.Stroke = snap.TimerRunning ? palette.Solid : palette.Pencil;
            ModeIconPath.StrokeThickness = 2.0;
        }
        else
        {
            ModeIconPath.Data = snap.TimerMode == 2 ? MoonModeGeo : FlameModeGeo;
            ModeIconPath.Stroke = null;
            ModeIconPath.Fill = snap.TimerRunning ? palette.Solid : palette.Pencil;
        }

        ClockText.Text = snap.FormattedClock;
        ClockText.Foreground = palette.Text;
        RunningDot.Fill = palette.Solid;
        RunningDot.Visibility = snap.TimerRunning ? Visibility.Visible : Visibility.Collapsed;

        PausedPill.Background = palette.Soft;
        PausedPillText.Foreground = palette.Brand;
        PausedPill.Visibility = !snap.TimerRunning && snap.TimerActive ? Visibility.Visible : Visibility.Collapsed;

        string detail = string.IsNullOrWhiteSpace(snap.TimerLabel) ? snap.TimerSubjectName : snap.TimerLabel;
        TimerSubtitleText.Text = string.IsNullOrWhiteSpace(detail)
            ? snap.TimerModeTitle
            : $"{snap.TimerModeTitle} · {detail}";
        TimerSubtitleText.Foreground = palette.Sub;

        // Timer buttons
        ToggleTimerButton.Background = palette.Solid;
        ToggleTimerIcon.Data = snap.TimerRunning ? PauseIconGeo : PlayIconGeo;
        ToggleTimerLabel.Text = snap.TimerRunning
            ? "暂停专注"
            : (snap.TimerActive ? "继续专注" : "开始专注");

        ResetTimerButton.Background = palette.Soft;
        ResetTimerIcon.Stroke = palette.Brand;

        // Summary metrics
        StudyDurationValue.Text = snap.FormattedStudyDuration;
        StudyDurationValue.Foreground = palette.Text;
        StudyDurationLabel.Foreground = palette.Sub;

        PlansValue.Text = $"{snap.TodayPlansDone}/{snap.TodayPlansTotal}";
        PlansValue.Foreground = palette.Text;
        PlansLabel.Foreground = palette.Sub;

        StreakValue.Text = $"{snap.StreakDays} 天";
        StreakValue.Foreground = palette.Text;
        StreakLabel.Foreground = palette.Sub;

        Divider1.Fill = palette.Line;
        Divider2.Fill = palette.Line;
        SummaryDivider.Fill = palette.Line;

        // Check-in button
        if (snap.CheckedInToday)
        {
            CheckInButton.Background = palette.Bg;
            CheckInIcon.Data = CheckGeo;
            CheckInIcon.Fill = null;
            CheckInIcon.Stroke = palette.Brand;
            CheckInIcon.StrokeThickness = 2.4;
            CheckInTitleText.Text = "今日已打卡";
            CheckInTitleText.Foreground = palette.Text;
            CheckInActionText.Text = "已记录";
            CheckInActionText.Foreground = palette.Sub;
        }
        else
        {
            CheckInButton.Background = palette.Soft;
            CheckInIcon.Data = SparkleGeo;
            CheckInIcon.Stroke = null;
            CheckInIcon.Fill = palette.Brand;
            CheckInTitleText.Text = "今日打卡";
            CheckInTitleText.Foreground = palette.Brand;
            CheckInActionText.Text = "一键打卡";
            CheckInActionText.Foreground = palette.Brand;
        }

        // 2x2 Quick Action Tiles
        OpenMainButton.Background = palette.Surface;
        OpenMainButton.BorderBrush = palette.Line;
        OpenMainIcon.Stroke = palette.Brand;
        OpenMainLabel.Foreground = palette.Text;

        bool floatActive = _controller.IsFloatingTimerVisible;
        FloatingTileButton.Background = floatActive ? palette.Soft : palette.Surface;
        FloatingTileButton.BorderBrush = floatActive ? palette.HighlightBorder : palette.Line;
        FloatingTileIcon.Stroke = floatActive ? palette.Solid : palette.Brand;
        FloatingTileLabel.Foreground = floatActive ? palette.Brand : palette.Text;

        AddPlanButton.Background = palette.Surface;
        AddPlanButton.BorderBrush = palette.Line;
        AddPlanIcon.Stroke = palette.Brand;
        AddPlanLabel.Foreground = palette.Text;

        ThemeTileButton.Background = palette.Surface;
        ThemeTileButton.BorderBrush = palette.Line;
        ThemeTileLabel.Text = dark ? "浅色模式" : "深色模式";
        ThemeTileLabel.Foreground = palette.Text;
        if (dark)
        {
            ThemeTileIcon.Data = SunIconGeo;
            ThemeTileIcon.Fill = null;
            ThemeTileIcon.Stroke = palette.Brand;
            ThemeTileIcon.StrokeThickness = 2.0;
        }
        else
        {
            ThemeTileIcon.Data = MoonModeGeo;
            ThemeTileIcon.Stroke = null;
            ThemeTileIcon.Fill = palette.Brand;
        }

        // Footer
        FooterStatusText.Foreground = palette.Sub;
        if (snap.PendingMistakesCount > 0)
        {
            FooterStatusText.Text = $"待复习错题 {snap.PendingMistakesCount}";
            MistakesButton.IsEnabled = true;
        }
        else
        {
            FooterStatusText.Text = $"今日专注 {snap.TodayFocusCount} 次";
            MistakesButton.IsEnabled = false;
        }

        QuitButtonText.Foreground = palette.Sub;
    }

    private void OnWindowDeactivated(object? sender, EventArgs e)
    {
        _lastDeactivatedUtc = DateTime.UtcNow;
        if (IsVisible)
        {
            Hide();
        }
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        if (!_controller.IsQuitting)
        {
            e.Cancel = true;
            Hide();
            return;
        }

        _controller.SnapshotChanged -= OnSnapshotChanged;
        _controller.ThemeChanged -= ApplyTheme;
        _controller.FloatingVisibilityChanged -= OnFloatingVisibilityChanged;
        base.OnClosing(e);
    }

    private void ToggleTimerButton_Click(object sender, RoutedEventArgs e) => _controller.ToggleTimer();

    private void ResetTimerButton_Click(object sender, RoutedEventArgs e) => _controller.ResetTimer();

    private void CheckInButton_Click(object sender, RoutedEventArgs e)
    {
        if (_controller.Snapshot.CheckedInToday)
        {
            Hide();
            _controller.ShowMainWindow("calendar");
        }
        else
        {
            _controller.CheckInToday();
        }
    }

    private void OpenMainButton_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        _controller.ShowMainWindow();
    }

    private void FloatingTileButton_Click(object sender, RoutedEventArgs e)
    {
        _controller.ToggleFloatingTimer();
    }

    private void AddPlanButton_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        _controller.OpenDialog("plan");
    }

    private void ThemeTileButton_Click(object sender, RoutedEventArgs e)
    {
        _controller.ToggleTheme();
    }

    private void MistakesButton_Click(object sender, RoutedEventArgs e)
    {
        if (_controller.Snapshot.PendingMistakesCount > 0)
        {
            Hide();
            _controller.ShowMainWindow("mistakes");
        }
    }

    private void QuitButton_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        _controller.QuitApp();
    }
}
