using System.IO;
using System.Windows.Threading;
using CatchMoonCore;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;
using WpfApp = System.Windows.Application;

namespace CatchMoonApp;

/// <summary>
/// Manages the Windows System Tray icon, hover tooltip, right-click context menu,
/// native balloon notifications, and left-click TrayPopoverWindow toggling.
/// </summary>
public sealed class TrayController : IDisposable
{
    private readonly DesktopController _controller;
    private readonly TrayPopoverWindow _popover;
    private readonly Dispatcher _dispatcher;

    private readonly Drawing.Icon _trayIcon;
    private readonly Forms.NotifyIcon _notifyIcon;
    private readonly Forms.ContextMenuStrip _contextMenu;

    private readonly Forms.ToolStripMenuItem _timerMenuItem;
    private readonly Forms.ToolStripMenuItem _floatingMenuItem;
    private readonly Forms.ToolStripMenuItem _themeMenuItem;

    private string? _lastNotificationPage;
    private bool _disposed;

    public TrayController(DesktopController controller, TrayPopoverWindow popover)
    {
        _controller = controller;
        _popover = popover;
        _dispatcher = WpfApp.Current?.Dispatcher ?? Dispatcher.CurrentDispatcher;

        _trayIcon = LoadTrayIcon();
        _contextMenu = new Forms.ContextMenuStrip();

        var openItem = new Forms.ToolStripMenuItem("打开自习室");
        openItem.Font = new Drawing.Font(openItem.Font, Drawing.FontStyle.Bold);
        openItem.Click += (_, _) => _controller.ShowMainWindow();

        _timerMenuItem = new Forms.ToolStripMenuItem("开始专注");
        _timerMenuItem.Click += (_, _) => _controller.ToggleTimer();

        _floatingMenuItem = new Forms.ToolStripMenuItem("专注浮窗");
        _floatingMenuItem.Click += (_, _) => _controller.ToggleFloatingTimer();

        _themeMenuItem = new Forms.ToolStripMenuItem("切换深浅色模式");
        _themeMenuItem.Click += (_, _) => _controller.ToggleTheme();

        var dataFolderItem = new Forms.ToolStripMenuItem("打开数据文件夹");
        dataFolderItem.Click += (_, _) => _controller.OpenDataFolder();

        var quitItem = new Forms.ToolStripMenuItem("退出 CatchMoon_Study");
        quitItem.Click += (_, _) => _controller.QuitApp();

        _contextMenu.Items.Add(openItem);
        _contextMenu.Items.Add(new Forms.ToolStripSeparator());
        _contextMenu.Items.Add(_timerMenuItem);
        _contextMenu.Items.Add(_floatingMenuItem);
        _contextMenu.Items.Add(_themeMenuItem);
        _contextMenu.Items.Add(new Forms.ToolStripSeparator());
        _contextMenu.Items.Add(dataFolderItem);
        _contextMenu.Items.Add(new Forms.ToolStripSeparator());
        _contextMenu.Items.Add(quitItem);

        _notifyIcon = new Forms.NotifyIcon
        {
            Icon = _trayIcon,
            Text = "CatchMoon_Study",
            ContextMenuStrip = _contextMenu,
            Visible = true
        };

        _notifyIcon.MouseUp += OnNotifyIconMouseUp;
        _notifyIcon.BalloonTipClicked += OnBalloonTipClicked;

        UpdateStatus(_controller.Snapshot);
    }

    public void UpdateStatus(DesktopSnapshot snapshot)
    {
        if (_disposed)
        {
            return;
        }

        string statusText;
        if (snapshot.TimerRunning)
        {
            statusText = $"CatchMoon_Study · {snapshot.TimerModeTitle}中 {snapshot.FormattedClock}";
        }
        else if (snapshot.TimerActive)
        {
            statusText = $"CatchMoon_Study · 已暂停 {snapshot.FormattedClock}";
        }
        else
        {
            statusText = $"CatchMoon_Study · 今日已学 {snapshot.FormattedStudyDuration}";
        }

        // NotifyIcon.Text throws ArgumentOutOfRangeException if >= 64 characters.
        _notifyIcon.Text = ClampNotifyText(statusText);

        _timerMenuItem.Text = snapshot.TimerRunning
            ? "暂停专注"
            : (snapshot.TimerActive ? "继续专注" : "开始专注");
        _floatingMenuItem.Checked = _controller.IsFloatingTimerVisible;
        _themeMenuItem.Text = _controller.IsDark ? "切换浅色模式" : "切换深色模式";
    }

    public void ShowNotification(string title, string body, string? page = null)
    {
        if (_disposed)
        {
            return;
        }

        _lastNotificationPage = page;
        try
        {
            string safeTitle = string.IsNullOrWhiteSpace(title) ? "CatchMoon_Study" : title;
            string safeBody = string.IsNullOrWhiteSpace(body) ? "点击返回自习室查看详情。" : body;
            _notifyIcon.ShowBalloonTip(5000, safeTitle, safeBody, Forms.ToolTipIcon.Info);
        }
        catch
        {
            // Ignore balloon notification errors on restricted sessions.
        }
    }

    private void OnNotifyIconMouseUp(object? sender, Forms.MouseEventArgs e)
    {
        if (e.Button != Forms.MouseButtons.Left)
        {
            return;
        }

        Drawing.Point cursorPos = Forms.Control.MousePosition;
        _dispatcher.BeginInvoke(() => _popover.ToggleNearTray(cursorPos));
    }

    private void OnBalloonTipClicked(object? sender, EventArgs e)
    {
        string? targetPage = _lastNotificationPage;
        _dispatcher.BeginInvoke(() => _controller.ShowMainWindow(targetPage));
    }

    private static string ClampNotifyText(string text)
    {
        if (string.IsNullOrEmpty(text))
        {
            return "CatchMoon_Study";
        }

        return text.Length <= 63 ? text : text[..62] + "…";
    }

    private static Drawing.Icon LoadTrayIcon()
    {
        try
        {
            string? exePath = Environment.ProcessPath;
            if (!string.IsNullOrEmpty(exePath) && File.Exists(exePath))
            {
                Drawing.Icon? extracted = Drawing.Icon.ExtractAssociatedIcon(exePath);
                if (extracted is not null)
                {
                    return extracted;
                }
            }
        }
        catch
        {
            // Fall back to default application icon.
        }

        return (Drawing.Icon)Drawing.SystemIcons.Application.Clone();
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _notifyIcon.MouseUp -= OnNotifyIconMouseUp;
        _notifyIcon.BalloonTipClicked -= OnBalloonTipClicked;
        _notifyIcon.Visible = false;
        _notifyIcon.Dispose();
        _contextMenu.Dispose();
        _trayIcon.Dispose();
    }
}
