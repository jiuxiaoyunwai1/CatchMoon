using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using WpfKeyEventArgs = System.Windows.Input.KeyEventArgs;

namespace CatchMoonApp;

public partial class CloudSyncWindow : Window
{
    private readonly DesktopController _controller;

    public CloudSyncWindow(DesktopController controller)
    {
        _controller = controller;
        InitializeComponent();

        _controller.ThemeChanged += ApplyTheme;
        _controller.CloudSyncStateChanged += OnCloudSyncStateChanged;

        SourceInitialized += (_, _) =>
        {
            DwmHelper.ApplyTitleBarTheme(this, _controller.IsDark);
            DwmHelper.ApplyRoundedCorners(this);
        };

        PreviewKeyDown += OnPreviewKeyDown;

        ServerUrlTextBox.Text = _controller.CloudConfig.ServerUrl;
        UpdatePlaceholderVisibility();
        ApplyTheme(_controller.IsDark);
        RenderState();
    }

    public void ShowPanel(Window? ownerWindow)
    {
        if (ownerWindow is { IsLoaded: true, IsVisible: true } && Owner != ownerWindow)
        {
            try
            {
                Owner = ownerWindow;
            }
            catch
            {
                // Ignore if owner cannot be attached in current window state.
            }
        }

        if (string.IsNullOrWhiteSpace(ServerUrlTextBox.Text) && !string.IsNullOrWhiteSpace(_controller.CloudConfig.ServerUrl))
        {
            ServerUrlTextBox.Text = _controller.CloudConfig.ServerUrl;
        }
        else if (_controller.CloudConfig.IsConnected)
        {
            ServerUrlTextBox.Text = _controller.CloudConfig.NormalizedServerUrl;
        }

        ApplyTheme(_controller.IsDark);
        RenderState();

        if (!IsVisible)
        {
            if (Owner is { IsVisible: true })
            {
                WindowStartupLocation = WindowStartupLocation.CenterOwner;
            }
            else
            {
                WindowStartupLocation = WindowStartupLocation.CenterScreen;
            }

            Show();
            UpdateLayout();
            CenterRelativeToOwnerOrScreen();
        }

        Topmost = true;
        Activate();
    }

    public void HidePanel()
    {
        if (_controller.IsCloudAuthWaiting)
        {
            _controller.CancelCloudAuth();
        }

        if (IsVisible)
        {
            Hide();
        }
    }

    public void ApplyTheme(bool dark)
    {
        ThemePalette palette = ThemePalette.For(dark);

        RootBorder.Background = palette.Bg;
        RootBorder.BorderBrush = palette.Line;

        CloudHeaderIcon.Stroke = palette.Brand;
        TitleText.Foreground = palette.Text;
        SubtitleText.Foreground = palette.Sub;

        CloseButton.Background = palette.Surface;
        CloseButton.BorderBrush = palette.Line;
        CloseIcon.Stroke = palette.Brand;

        ServerUrlLabel.Foreground = palette.Sub;
        ServerUrlBoxBorder.Background = palette.Surface;
        ServerUrlBoxBorder.BorderBrush = palette.Line;
        ServerUrlPlaceholder.Foreground = palette.Sub;
        ServerUrlTextBox.Foreground = palette.Text;
        ServerUrlTextBox.CaretBrush = palette.Brand;

        StatusCard.Background = palette.Surface;
        StatusCard.BorderBrush = palette.Line;
        StatusMessageText.Foreground = palette.Sub;

        PasskeyLoginButton.Background = palette.Solid;
        CancelWaitButton.Background = palette.Soft;
        CancelWaitButton.BorderBrush = palette.HighlightBorder;
        CancelWaitButtonText.Foreground = palette.Brand;

        SyncNowButton.Background = palette.Solid;
        OpenCloudWebButton.Background = palette.Surface;
        OpenCloudWebButton.BorderBrush = palette.Line;
        OpenCloudWebButtonText.Foreground = palette.Text;
        LogoutButton.Background = palette.Surface;
        LogoutButton.BorderBrush = palette.Line;
        LogoutButtonText.Foreground = palette.Brand;

        ApplyStatusPillTheme(palette);
        DwmHelper.ApplyTitleBarTheme(this, dark);
    }

    private void OnCloudSyncStateChanged()
    {
        RenderState();
    }

    private void RenderState()
    {
        ThemePalette palette = ThemePalette.For(_controller.IsDark);
        bool waiting = _controller.IsCloudAuthWaiting;
        bool connected = _controller.CloudConfig.IsConnected;
        bool syncing = _controller.IsCloudSyncing;

        if (waiting)
        {
            StatusPillText.Text = "等待验证";
            DisconnectedActions.Visibility = Visibility.Collapsed;
            WaitingActions.Visibility = Visibility.Visible;
            ConnectedActions.Visibility = Visibility.Collapsed;
            ServerUrlTextBox.IsReadOnly = true;
        }
        else if (connected)
        {
            StatusPillText.Text = "已连接";
            DisconnectedActions.Visibility = Visibility.Collapsed;
            WaitingActions.Visibility = Visibility.Collapsed;
            ConnectedActions.Visibility = Visibility.Visible;
            ServerUrlTextBox.IsReadOnly = true;

            if (!string.Equals(ServerUrlTextBox.Text, _controller.CloudConfig.NormalizedServerUrl, StringComparison.Ordinal))
            {
                ServerUrlTextBox.Text = _controller.CloudConfig.NormalizedServerUrl;
            }
        }
        else
        {
            StatusPillText.Text = "未配置";
            DisconnectedActions.Visibility = Visibility.Visible;
            WaitingActions.Visibility = Visibility.Collapsed;
            ConnectedActions.Visibility = Visibility.Collapsed;
            ServerUrlTextBox.IsReadOnly = false;
        }

        ApplyStatusPillTheme(palette);

        SyncNowButton.IsEnabled = !syncing;
        SyncNowButtonText.Text = syncing ? "正在同步…" : "立即同步";

        StatusMessageText.Text = _controller.GetCloudStatusDisplayText();
        UpdatePlaceholderVisibility();
    }

    private void ApplyStatusPillTheme(ThemePalette palette)
    {
        if (_controller.CloudConfig.IsConnected && !_controller.IsCloudAuthWaiting)
        {
            StatusPill.Background = palette.Solid;
            StatusPillText.Foreground = palette.White;
        }
        else if (_controller.IsCloudAuthWaiting)
        {
            StatusPill.Background = palette.Soft;
            StatusPillText.Foreground = palette.Brand;
        }
        else
        {
            StatusPill.Background = palette.Surface;
            StatusPillText.Foreground = palette.Sub;
        }
    }

    private void CenterRelativeToOwnerOrScreen()
    {
        double w = ActualWidth > 0 ? ActualWidth : Width;
        double h = ActualHeight > 0 ? ActualHeight : 280;

        if (Owner is { IsVisible: true, WindowState: not WindowState.Minimized } owner)
        {
            Left = owner.Left + (owner.ActualWidth - w) / 2.0;
            Top = owner.Top + (owner.ActualHeight - h) / 2.0;
            return;
        }

        Rect workArea = SystemParameters.WorkArea;
        Left = workArea.Left + (workArea.Width - w) / 2.0;
        Top = workArea.Top + (workArea.Height - h) / 2.0;
    }

    private void UpdatePlaceholderVisibility()
    {
        ServerUrlPlaceholder.Visibility = string.IsNullOrEmpty(ServerUrlTextBox.Text)
            ? Visibility.Visible
            : Visibility.Collapsed;
    }

    private void ServerUrlTextBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        UpdatePlaceholderVisibility();
    }

    private void OnPreviewKeyDown(object sender, WpfKeyEventArgs e)
    {
        if (e.Key == Key.Escape)
        {
            HidePanel();
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Enter
            && !_controller.IsCloudAuthWaiting
            && !_controller.CloudConfig.IsConnected
            && ServerUrlTextBox.IsFocused)
        {
            _ = _controller.StartCloudPasskeyLoginAsync(ServerUrlTextBox.Text);
            e.Handled = true;
        }
    }

    private void RootBorder_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.LeftButton != MouseButtonState.Pressed)
        {
            return;
        }

        if (IsInsideInteractiveControl(e.OriginalSource as DependencyObject))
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

    private static bool IsInsideInteractiveControl(DependencyObject? source)
    {
        DependencyObject? current = source;
        while (current is not null)
        {
            if (current is ButtonBase or TextBoxBase)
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
            HidePanel();
            return;
        }

        _controller.ThemeChanged -= ApplyTheme;
        _controller.CloudSyncStateChanged -= OnCloudSyncStateChanged;
        base.OnClosing(e);
    }

    private void CloseButton_Click(object sender, RoutedEventArgs e) => HidePanel();

    private void PasskeyLoginButton_Click(object sender, RoutedEventArgs e) =>
        _ = _controller.StartCloudPasskeyLoginAsync(ServerUrlTextBox.Text);

    private void CancelWaitButton_Click(object sender, RoutedEventArgs e) =>
        _controller.CancelCloudAuth();

    private void SyncNowButton_Click(object sender, RoutedEventArgs e) =>
        _ = _controller.SyncCloudNowAsync();

    private void OpenCloudWebButton_Click(object sender, RoutedEventArgs e) =>
        _controller.OpenCloudWeb();

    private void LogoutButton_Click(object sender, RoutedEventArgs e) =>
        _controller.LogoutCloudSync();
}
