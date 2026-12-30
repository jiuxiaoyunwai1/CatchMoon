using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Input;
using CatchMoonCore;
using Microsoft.Web.WebView2.Core;
using WpfKeyEventArgs = System.Windows.Input.KeyEventArgs;
using WpfMessageBox = System.Windows.MessageBox;
using WpfMessageBoxButton = System.Windows.MessageBoxButton;
using WpfMessageBoxImage = System.Windows.MessageBoxImage;
using WpfMessageBoxResult = System.Windows.MessageBoxResult;

namespace CatchMoonApp;

public partial class MainWindow : Window
{
    private const string WebView2DownloadUrl = "https://developer.microsoft.com/zh-cn/microsoft-edge/webview2/#download-section";

    private readonly DesktopController _controller;
    private bool _webViewInitialized;
    private bool _isFullscreen;
    private WindowStyle _restoreWindowStyle = WindowStyle.SingleBorderWindow;
    private WindowState _restoreWindowState = WindowState.Normal;
    private ResizeMode _restoreResizeMode = ResizeMode.CanResize;

    public MainWindow(DesktopController controller)
    {
        _controller = controller;
        InitializeComponent();

        ApplyTheme(_controller.IsDark);
        WebView.DefaultBackgroundColor = ThemePalette.For(_controller.IsDark).WebViewBackgroundColor;

        SourceInitialized += OnSourceInitialized;
        Loaded += OnLoaded;
        Activated += OnActivated;
        PreviewKeyDown += OnPreviewKeyDown;
        WebView.KeyDown += OnWebViewKeyDown;
    }

    private void OnSourceInitialized(object? sender, EventArgs e)
    {
        DwmHelper.ApplyTitleBarTheme(this, _controller.IsDark);
    }

    private void OnActivated(object? sender, EventArgs e)
    {
        _controller.OnForegroundActivated();
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_webViewInitialized)
        {
            return;
        }

        _webViewInitialized = true;
        await InitializeWebViewAsync();
    }

    private async Task InitializeWebViewAsync()
    {
        try
        {
            // Verify WebView2 Runtime availability first for a crisp error experience.
            string version = CoreWebView2Environment.GetAvailableBrowserVersionString();
            if (string.IsNullOrWhiteSpace(version))
            {
                HandleMissingWebView2Runtime();
                return;
            }
        }
        catch (WebView2RuntimeNotFoundException)
        {
            HandleMissingWebView2Runtime();
            return;
        }
        catch
        {
            // Fall through to CreateAsync which will raise the concrete error if unavailable.
        }

        try
        {
            string userDataFolder = Path.Combine(_controller.Persistence.BaseDirectory, "WebView2Cache");
            Directory.CreateDirectory(userDataFolder);

            CoreWebView2Environment environment = await CoreWebView2Environment.CreateAsync(
                browserExecutableFolder: null,
                userDataFolder: userDataFolder);

            WebView.DefaultBackgroundColor = ThemePalette.For(_controller.IsDark).WebViewBackgroundColor;
            await WebView.EnsureCoreWebView2Async(environment);

            CoreWebView2 core = WebView.CoreWebView2;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.AreDefaultContextMenusEnabled = true;
            core.Settings.IsZoomControlEnabled = true;
#if DEBUG
            core.Settings.AreDevToolsEnabled = true;
#else
            core.Settings.AreDevToolsEnabled = false;
#endif

            string webRoot = _controller.ResolveWebRoot();
            if (!Directory.Exists(webRoot) || !File.Exists(Path.Combine(webRoot, "index.html")))
            {
                ShowOverlayMessage(
                    "未找到前端页面资源",
                    $"请确认已构建前端并包含 index.html：\n{webRoot}",
                    showDownloadButton: false);
                return;
            }

            core.SetVirtualHostNameToFolderMapping(
                DesktopBridgeScript.VirtualHostName,
                webRoot,
                CoreWebView2HostResourceAccessKind.Allow);

            string? initialStudyJson = _controller.Persistence.LoadRawStudyData();
            DailySettings daily = _controller.Persistence.LoadDailySettings();

            string startScript = DesktopBridgeScript.MakeDocumentStartScript(
                initialStudyJson,
                daily.Time ?? string.Empty,
                daily.ShownDate ?? string.Empty);
            await core.AddScriptToExecuteOnDocumentCreatedAsync(startScript);

            string endScript = DesktopBridgeScript.MakeDocumentEndScript();
            string endOnDomReady =
                "document.addEventListener('DOMContentLoaded', function() {\n" +
                endScript +
                "\n}, { once: true });";
            await core.AddScriptToExecuteOnDocumentCreatedAsync(endOnDomReady);

            core.WebMessageReceived += Core_WebMessageReceived;
            core.NavigationStarting += Core_NavigationStarting;
            core.NavigationCompleted += Core_NavigationCompleted;
            core.NewWindowRequested += Core_NewWindowRequested;

            core.Navigate(DesktopBridgeScript.EntryUrl);
        }
        catch (WebView2RuntimeNotFoundException)
        {
            HandleMissingWebView2Runtime();
        }
        catch (Exception ex)
        {
            ShowOverlayMessage(
                "WebView2 初始化失败",
                $"无法启动内嵌浏览器组件：{ex.Message}",
                showDownloadButton: true);
        }
    }

    private void HandleMissingWebView2Runtime()
    {
        ShowOverlayMessage(
            "需要安装 Microsoft Edge WebView2 运行时",
            "CatchMoon_Study 依赖系统内置的 Microsoft Edge WebView2 运行时。请下载安装后重新启动应用。",
            showDownloadButton: true);

        WpfMessageBoxResult result = WpfMessageBox.Show(
            this,
            "未检测到 Microsoft Edge WebView2 运行时，无法显示自习室页面。\n\n是否立即打开微软官方下载页面？",
            "CatchMoon_Study",
            WpfMessageBoxButton.YesNo,
            WpfMessageBoxImage.Information);

        if (result == WpfMessageBoxResult.Yes)
        {
            OpenExternalUri(new Uri(WebView2DownloadUrl));
        }
    }

    private void ShowOverlayMessage(string title, string subtitle, bool showDownloadButton)
    {
        LoadingTitle.Text = title;
        LoadingSubtitle.Text = subtitle;
        DownloadRuntimeButton.Visibility = showDownloadButton ? Visibility.Visible : Visibility.Collapsed;
        LoadingOverlay.Visibility = Visibility.Visible;
    }

    private void DownloadRuntimeButton_Click(object sender, RoutedEventArgs e)
    {
        OpenExternalUri(new Uri(WebView2DownloadUrl));
    }

    private void Core_WebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            BridgeEvent? evt = DesktopBridgeScript.ParseMessageJson(e.WebMessageAsJson);
            if (evt is not null)
            {
                _controller.HandleBridgeEvent(evt);
            }
        }
        catch
        {
            // Ignore malformed messages from web layer.
        }
    }

    private void Core_NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs e)
    {
        if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out Uri? uri))
        {
            return;
        }

        if ((uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps)
            && !uri.Host.Equals(DesktopBridgeScript.VirtualHostName, StringComparison.OrdinalIgnoreCase))
        {
            e.Cancel = true;
            OpenExternalUri(uri);
        }
    }

    private async void Core_NavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        if (e.IsSuccess && WebView.CoreWebView2 is not null)
        {
            try
            {
                await WebView.CoreWebView2.ExecuteScriptAsync(DesktopBridgeScript.MakeDocumentEndScript());
            }
            catch
            {
                // Non-fatal if document already ran end script.
            }

            LoadingOverlay.Visibility = Visibility.Collapsed;
        }
    }

    private void Core_NewWindowRequested(object? sender, CoreWebView2NewWindowRequestedEventArgs e)
    {
        e.Handled = true;
        if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out Uri? uri))
        {
            return;
        }

        if (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps)
        {
            if (uri.Host.Equals(DesktopBridgeScript.VirtualHostName, StringComparison.OrdinalIgnoreCase))
            {
                WebView.CoreWebView2?.Navigate(uri.AbsoluteUri);
            }
            else
            {
                OpenExternalUri(uri);
            }
        }
    }

    public void DispatchToWeb(string action, string? arg = null)
    {
        if (WebView.CoreWebView2 is null)
        {
            return;
        }

        string js = DesktopBridgeScript.JsDispatchCommand(action, arg);
        _ = WebView.CoreWebView2.ExecuteScriptAsync(js);
    }

    public void ApplyTheme(bool dark)
    {
        ThemePalette palette = ThemePalette.For(dark);
        Background = palette.Bg;
        LoadingOverlay.Background = palette.Bg;
        LoadingTitle.Foreground = palette.Text;
        LoadingSubtitle.Foreground = palette.Sub;
        DownloadRuntimeButton.Background = palette.Solid;
        WebView.DefaultBackgroundColor = palette.WebViewBackgroundColor;
        DwmHelper.ApplyTitleBarTheme(this, dark);
    }

    public void ShowAndFocus()
    {
        if (!IsVisible)
        {
            Show();
        }

        if (WindowState == WindowState.Minimized)
        {
            WindowState = WindowState.Normal;
        }

        Activate();

        // Momentary Topmost toggle ensures Windows brings the window to foreground reliably.
        bool previousTopmost = Topmost;
        Topmost = true;
        Topmost = previousTopmost || _controller.IsAlwaysOnTop;
        Focus();
    }

    public void SetAlwaysOnTop(bool alwaysOnTop)
    {
        Topmost = alwaysOnTop;
    }

    public void ZoomIn()
    {
        if (WebView.CoreWebView2 is null) return;
        WebView.ZoomFactor = Math.Min(2.0, Math.Round(WebView.ZoomFactor + 0.1, 2));
    }

    public void ZoomOut()
    {
        if (WebView.CoreWebView2 is null) return;
        WebView.ZoomFactor = Math.Max(0.6, Math.Round(WebView.ZoomFactor - 0.1, 2));
    }

    public void ResetZoom()
    {
        if (WebView.CoreWebView2 is null) return;
        WebView.ZoomFactor = 1.0;
    }

    public void ReloadWebView()
    {
        if (WebView.CoreWebView2 is null) return;
        WebView.CoreWebView2.Reload();
    }

    public void ToggleFullscreen()
    {
        if (!_isFullscreen)
        {
            _restoreWindowStyle = WindowStyle;
            _restoreWindowState = WindowState;
            _restoreResizeMode = ResizeMode;

            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            if (WindowState == WindowState.Maximized)
            {
                WindowState = WindowState.Normal;
            }

            WindowState = WindowState.Maximized;
            _isFullscreen = true;
        }
        else
        {
            ResizeMode = _restoreResizeMode;
            WindowStyle = _restoreWindowStyle;
            WindowState = _restoreWindowState;
            _isFullscreen = false;
            DwmHelper.ApplyTitleBarTheme(this, _controller.IsDark);
        }
    }

    private void OnPreviewKeyDown(object sender, WpfKeyEventArgs e)
    {
        Key key = e.Key == Key.System ? e.SystemKey : e.Key;
        ModifierKeys mods = Keyboard.Modifiers;
        bool ctrl = mods.HasFlag(ModifierKeys.Control);
        bool shift = mods.HasFlag(ModifierKeys.Shift);
        bool alt = mods.HasFlag(ModifierKeys.Alt);

        if (key == Key.F11 && !ctrl && !shift && !alt)
        {
            ToggleFullscreen();
            e.Handled = true;
            return;
        }

        if (ctrl && alt && shift && key == Key.S)
        {
            _controller.ToggleCloudSyncWindow();
            e.Handled = true;
            return;
        }

        if (ctrl && !shift && !alt)
        {
            switch (key)
            {
                case Key.D1:
                case Key.NumPad1:
                    _controller.Navigate("overview");
                    e.Handled = true;
                    return;
                case Key.D2:
                case Key.NumPad2:
                    _controller.Navigate("plans");
                    e.Handled = true;
                    return;
                case Key.D3:
                case Key.NumPad3:
                    _controller.Navigate("subjects");
                    e.Handled = true;
                    return;
                case Key.D4:
                case Key.NumPad4:
                    _controller.Navigate("focus");
                    e.Handled = true;
                    return;
                case Key.D5:
                case Key.NumPad5:
                    _controller.Navigate("stats");
                    e.Handled = true;
                    return;
                case Key.D6:
                case Key.NumPad6:
                    _controller.Navigate("calendar");
                    e.Handled = true;
                    return;
                case Key.D7:
                case Key.NumPad7:
                    _controller.Navigate("mistakes");
                    e.Handled = true;
                    return;
                case Key.N:
                    _controller.OpenDialog("plan");
                    e.Handled = true;
                    return;
                case Key.E:
                    _controller.OpenDialog("export");
                    e.Handled = true;
                    return;
                case Key.I:
                    _controller.OpenDialog("import");
                    e.Handled = true;
                    return;
                case Key.OemComma:
                    _controller.OpenDialog("settings");
                    e.Handled = true;
                    return;
                case Key.R:
                    _controller.OpenDialog("reminders");
                    e.Handled = true;
                    return;
                case Key.OemPlus:
                case Key.Add:
                    _controller.ZoomIn();
                    e.Handled = true;
                    return;
                case Key.OemMinus:
                case Key.Subtract:
                    _controller.ZoomOut();
                    e.Handled = true;
                    return;
                case Key.D0:
                case Key.NumPad0:
                    _controller.ResetZoom();
                    e.Handled = true;
                    return;
            }
        }

        if (ctrl && shift && !alt)
        {
            switch (key)
            {
                case Key.L:
                    _controller.OpenDialog("log");
                    e.Handled = true;
                    return;
                case Key.M:
                    _controller.OpenDialog("mistake");
                    e.Handled = true;
                    return;
                case Key.P:
                    _controller.ToggleTimer();
                    e.Handled = true;
                    return;
                case Key.F:
                    _controller.ToggleFloatingTimer();
                    e.Handled = true;
                    return;
                case Key.D:
                    _controller.ToggleTheme();
                    e.Handled = true;
                    return;
                case Key.O:
                    _controller.OpenDataFolder();
                    e.Handled = true;
                    return;
                case Key.OemPlus:
                    _controller.ZoomIn();
                    e.Handled = true;
                    return;
            }
        }

        if (alt && !ctrl && !shift && key == Key.T)
        {
            _controller.ToggleAlwaysOnTop();
            e.Handled = true;
            return;
        }

        if (alt && shift && !ctrl && key == Key.R)
        {
            _controller.ResetTimer();
            e.Handled = true;
        }
    }

    private void OnWebViewKeyDown(object sender, WpfKeyEventArgs e)
    {
        if (e.Handled)
        {
            return;
        }

        Key key = e.Key == Key.System ? e.SystemKey : e.Key;
        ModifierKeys mods = Keyboard.Modifiers;
        if (mods.HasFlag(ModifierKeys.Control)
            && mods.HasFlag(ModifierKeys.Alt)
            && mods.HasFlag(ModifierKeys.Shift)
            && key == Key.S)
        {
            _controller.ToggleCloudSyncWindow();
            e.Handled = true;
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

        try
        {
            WebView.Dispose();
        }
        catch
        {
            // Ignore shutdown cleanup errors.
        }

        base.OnClosing(e);
    }

    private static void OpenExternalUri(Uri uri)
    {
        try
        {
            Process.Start(new ProcessStartInfo(uri.AbsoluteUri)
            {
                UseShellExecute = true
            });
        }
        catch
        {
            // Ignore if default browser cannot be launched.
        }
    }
}
