using System.ComponentModel;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using CatchMoonCore;

namespace CatchMoonApp;

public partial class FloatingTimerWindow : Window
{
    private static readonly Geometry PlayIconGeo = Geometry.Parse("M8,5 L8,19 L19,12 Z");
    private static readonly Geometry PauseIconGeo = Geometry.Parse("M6,5 L10,5 L10,19 L6,19 Z M14,5 L18,5 L18,19 L14,19 Z");
    private static readonly Geometry FlameModeGeo = Geometry.Parse("M12,2 C12,2 17,7.5 17,13 A5,5 0 0 1 7,13 C7,10.5 8.5,8 10,6.5 C10,8.5 11.2,9.5 12,9.5 C12.8,9.5 13,8 12,2 Z");
    private static readonly Geometry CupModeGeo = Geometry.Parse("M4,8 L16,8 L16,15 A4,4 0 0 1 12,19 L8,19 A4,4 0 0 1 4,15 Z M16,10 L18,10 A2,2 0 0 1 18,14 L16,14");
    private static readonly Geometry MoonModeGeo = Geometry.Parse("M21,12.79 A9,9 0 1 1 11.21,3 A7,7 0 0 0 21,12.79 Z");

    private readonly DesktopController _controller;
    private bool _hasPositioned;
    private bool _isHovered;

    public FloatingTimerWindow(DesktopController controller)
    {
        _controller = controller;
        InitializeComponent();

        _controller.SnapshotChanged += OnSnapshotChanged;
        _controller.ThemeChanged += ApplyTheme;

        SourceInitialized += (_, _) => DwmHelper.ApplyRoundedCorners(this);
        Render(_controller.Snapshot, _controller.IsDark);
    }

    public void ShowPanel()
    {
        if (!_hasPositioned)
        {
            PositionAtDefaultCorner();
            _hasPositioned = true;
        }

        Render(_controller.Snapshot, _controller.IsDark);
        if (!IsVisible)
        {
            Show();
        }

        Topmost = true;
    }

    public void HidePanel()
    {
        if (IsVisible)
        {
            Hide();
        }
    }

    public void ApplyTheme(bool dark)
    {
        Render(_controller.Snapshot, dark);
    }

    private void PositionAtDefaultCorner()
    {
        Rect workArea = SystemParameters.WorkArea;
        Left = Math.Max(workArea.Left + 12.0, workArea.Right - Width - 20.0);
        Top = workArea.Top + 20.0;
    }

    private void OnSnapshotChanged(DesktopSnapshot snapshot, bool dark)
    {
        Render(snapshot, dark);
    }

    private void Render(DesktopSnapshot snap, bool dark)
    {
        ThemePalette palette = ThemePalette.For(dark);

        CardBorder.Background = palette.FloatingBg;
        CardBorder.BorderBrush = palette.Line;

        RingTrack.Stroke = palette.Line;
        RingProgressArc.Stroke = palette.Solid;
        RingProgressArc.Data = ArcGeometryHelper.CreateProgressArc(26.0, 26.0, 20.75, (double)snap.TimerProgress);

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

        string detail = string.IsNullOrWhiteSpace(snap.TimerLabel) ? snap.TimerSubjectName : snap.TimerLabel;
        SubtitleText.Text = string.IsNullOrWhiteSpace(detail)
            ? snap.TimerModeTitle
            : $"{snap.TimerModeTitle} · {detail}";
        SubtitleText.Foreground = palette.Sub;

        ToggleButton.Background = palette.Solid;
        ToggleIcon.Data = snap.TimerRunning ? PauseIconGeo : PlayIconGeo;
        ToggleLabel.Text = snap.TimerRunning
            ? "暂停"
            : (snap.TimerActive ? "继续" : "开始");

        ResetButton.Background = palette.Surface;
        ResetButton.BorderBrush = palette.Line;
        ResetIcon.Stroke = palette.Brand;

        OpenWindowButton.Background = palette.Surface;
        OpenWindowButton.BorderBrush = palette.Line;
        OpenWindowIcon.Stroke = palette.Brand;

        CloseButton.Background = palette.Surface;
        CloseButton.BorderBrush = palette.Line;
        CloseIcon.Stroke = palette.Brand;

        UpdateControlsOpacity(snap.TimerRunning);
    }

    private void UpdateControlsOpacity(bool timerRunning)
    {
        ControlsRow.Opacity = (_isHovered || !timerRunning) ? 1.0 : 0.86;
    }

    private void CardBorder_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.LeftButton != MouseButtonState.Pressed)
        {
            return;
        }

        if (IsInsideButton(e.OriginalSource as DependencyObject))
        {
            return;
        }

        try
        {
            DragMove();
        }
        catch
        {
            // Ignore DragMove race if mouse button was already released.
        }
    }

    private void CardBorder_MouseEnter(object sender, System.Windows.Input.MouseEventArgs e)
    {
        _isHovered = true;
        UpdateControlsOpacity(_controller.Snapshot.TimerRunning);
    }

    private void CardBorder_MouseLeave(object sender, System.Windows.Input.MouseEventArgs e)
    {
        _isHovered = false;
        UpdateControlsOpacity(_controller.Snapshot.TimerRunning);
    }

    private static bool IsInsideButton(DependencyObject? source)
    {
        DependencyObject? current = source;
        while (current is not null)
        {
            if (current is ButtonBase)
            {
                return true;
            }

            current = VisualTreeHelper.GetParent(current);
        }

        return false;
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        if (!_controller.IsQuitting)
        {
            e.Cancel = true;
            _controller.SetFloatingTimerVisible(false);
            return;
        }

        _controller.SnapshotChanged -= OnSnapshotChanged;
        _controller.ThemeChanged -= ApplyTheme;
        base.OnClosing(e);
    }

    private void ToggleButton_Click(object sender, RoutedEventArgs e) => _controller.ToggleTimer();

    private void ResetButton_Click(object sender, RoutedEventArgs e) => _controller.ResetTimer();

    private void OpenWindowButton_Click(object sender, RoutedEventArgs e) => _controller.ShowMainWindow("focus");

    private void CloseButton_Click(object sender, RoutedEventArgs e) => _controller.SetFloatingTimerVisible(false);
}
