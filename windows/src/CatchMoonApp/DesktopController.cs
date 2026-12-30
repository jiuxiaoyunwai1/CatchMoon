using System.Diagnostics;
using System.IO;
using System.Media;
using System.Text;
using System.Windows.Threading;
using CatchMoonCore;
using Microsoft.Win32;
using WpfApp = System.Windows.Application;
using WpfMessageBox = System.Windows.MessageBox;
using WpfMessageBoxButton = System.Windows.MessageBoxButton;
using WpfMessageBoxImage = System.Windows.MessageBoxImage;

namespace CatchMoonApp;

/// <summary>
/// Central desktop coordinator bridging CatchMoonCore persistence/state,
/// WebView2 MainWindow, System Tray popover, Floating Timer, and native Windows notifications.
/// </summary>
public sealed class DesktopController : IDisposable
{
    public const string GitHubRepositoryUrl = "https://github.com/jiuxiaoyunwai1/CatchMoon";

    public PersistenceStore Persistence { get; }

    public DesktopSnapshot Snapshot { get; private set; }
    public bool IsDark { get; private set; }
    public bool IsFloatingTimerVisible { get; private set; }
    public bool IsAlwaysOnTop { get; private set; }
    public string CurrentPage { get; private set; } = "overview";
    public bool IsQuitting { get; set; }

    public MainWindow? MainWindow { get; set; }
    public TrayController? TrayController { get; set; }
    public FloatingTimerWindow? FloatingTimerWindow { get; set; }
    public TrayPopoverWindow? TrayPopoverWindow { get; set; }

    public event Action<DesktopSnapshot, bool>? SnapshotChanged;
    public event Action<bool>? ThemeChanged;
    public event Action<bool>? FloatingVisibilityChanged;
    public event Action<bool>? AlwaysOnTopChanged;

    private readonly Dispatcher _dispatcher;
    private readonly DispatcherTimer _tickTimer;
    private readonly HashSet<string> _deliveredNotificationIds = new(StringComparer.Ordinal);
    private readonly List<(string Action, string? Arg)> _pendingCommands = new();

    private DailySettings _dailySettings;
    private string _dailyNotifiedDate = string.Empty;
    private bool _isWebReady;
    private bool _disposed;

    public DesktopController(PersistenceStore? persistence = null)
    {
        _dispatcher = WpfApp.Current?.Dispatcher ?? Dispatcher.CurrentDispatcher;
        Persistence = persistence ?? new PersistenceStore();

        _dailySettings = Persistence.LoadDailySettings();
        StudyData? studyData = Persistence.LoadStudyData();
        Snapshot = studyData is not null
            ? DesktopSnapshot.From(studyData, _dailySettings, DateTimeOffset.Now)
            : DesktopSnapshot.Placeholder;
        IsDark = Snapshot.Dark;

        _tickTimer = new DispatcherTimer(DispatcherPriority.Normal, _dispatcher)
        {
            Interval = TimeSpan.FromSeconds(1)
        };
        _tickTimer.Tick += OnTick;
        _tickTimer.Start();
    }

    public string ResolveWebRoot()
    {
        string bundledWeb = Path.Combine(AppContext.BaseDirectory, "web");
        if (File.Exists(Path.Combine(bundledWeb, "index.html")))
        {
            return bundledWeb;
        }

        string[] searchBases =
        {
            AppContext.BaseDirectory,
            Environment.CurrentDirectory
        };

        foreach (string basePath in searchBases)
        {
            string? current = basePath;
            for (int depth = 0; depth < 7 && !string.IsNullOrEmpty(current); depth++)
            {
                string candidate = Path.Combine(current, "dist");
                if (File.Exists(Path.Combine(candidate, "index.html")))
                {
                    return candidate;
                }

                DirectoryInfo? parent = Directory.GetParent(current);
                if (parent is null || string.Equals(parent.FullName, current, StringComparison.OrdinalIgnoreCase))
                {
                    break;
                }

                current = parent.FullName;
            }
        }

        return bundledWeb;
    }

    public void HandleBridgeEvent(BridgeEvent evt)
    {
        RunOnUiThread(() => HandleBridgeEventCore(evt));
    }

    private void HandleBridgeEventCore(BridgeEvent evt)
    {
        switch (evt.Kind)
        {
            case BridgeEventKind.Ready:
                _isWebReady = true;
                if (_pendingCommands.Count > 0)
                {
                    var queued = _pendingCommands.ToArray();
                    _pendingCommands.Clear();
                    foreach ((string action, string? arg) in queued)
                    {
                        MainWindow?.DispatchToWeb(action, arg);
                    }
                }

                MainWindow?.DispatchToWeb("setFloatingState", IsFloatingTimerVisible ? "true" : "false");
                ApplyThemeAcrossWindows(IsDark);
                TrayController?.UpdateStatus(Snapshot);
                SnapshotChanged?.Invoke(Snapshot, IsDark);
                break;

            case BridgeEventKind.StorageSet:
            {
                string key = evt.Key ?? string.Empty;
                string value = evt.Value ?? string.Empty;

                if (string.Equals(key, DesktopBridgeScript.StudyStorageKey, StringComparison.Ordinal))
                {
                    TrySafe(() => Persistence.SaveRawStudyData(value));
                    RefreshSnapshotFromDisk();
                }
                else if (string.Equals(key, DesktopBridgeScript.DailyTimeKey, StringComparison.Ordinal))
                {
                    TrySafe(() => Persistence.SaveDailyTime(value));
                    RefreshSnapshotFromDisk();
                }
                else if (string.Equals(key, DesktopBridgeScript.DailyShownKey, StringComparison.Ordinal))
                {
                    TrySafe(() => Persistence.SaveDailyShownDate(value));
                    RefreshSnapshotFromDisk();
                }

                break;
            }

            case BridgeEventKind.StorageRemove:
            {
                string key = evt.Key ?? string.Empty;

                if (string.Equals(key, DesktopBridgeScript.StudyStorageKey, StringComparison.Ordinal))
                {
                    TrySafe(() => Persistence.RemoveStudyData());
                    RefreshSnapshotFromDisk();
                }
                else if (string.Equals(key, DesktopBridgeScript.DailyTimeKey, StringComparison.Ordinal))
                {
                    TrySafe(() => Persistence.SaveDailyTime(string.Empty));
                    RefreshSnapshotFromDisk();
                }
                else if (string.Equals(key, DesktopBridgeScript.DailyShownKey, StringComparison.Ordinal))
                {
                    TrySafe(() => Persistence.SaveDailyShownDate(string.Empty));
                    RefreshSnapshotFromDisk();
                }

                break;
            }

            case BridgeEventKind.ThemeChanged:
            {
                bool dark = evt.Dark;
                IsDark = dark;
                Snapshot = Snapshot with { Dark = dark };
                ApplyThemeAcrossWindows(dark);
                SnapshotChanged?.Invoke(Snapshot, IsDark);
                break;
            }

            case BridgeEventKind.TimerReminder:
            {
                string id = string.IsNullOrWhiteSpace(evt.Id)
                    ? $"timer-{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}"
                    : evt.Id;

                if (_deliveredNotificationIds.Add(id))
                {
                    string title = string.IsNullOrWhiteSpace(evt.Title) ? "专注提醒" : evt.Title;
                    string message = string.IsNullOrWhiteSpace(evt.Message) ? "本轮计时已结束，休息一下吧。" : evt.Message;
                    TrayController?.ShowNotification(title, message, "focus");
                    PlayNotificationChime();
                }

                break;
            }

            case BridgeEventKind.DailyReminder:
            {
                string date = evt.Date ?? string.Empty;
                string id = string.IsNullOrWhiteSpace(evt.Id) ? $"daily-{date}" : evt.Id;

                if ((string.IsNullOrEmpty(date) || !string.Equals(date, _dailyNotifiedDate, StringComparison.Ordinal))
                    && _deliveredNotificationIds.Add(id))
                {
                    if (!string.IsNullOrEmpty(date))
                    {
                        _dailyNotifiedDate = date;
                    }

                    string title = string.IsNullOrWhiteSpace(evt.Title) ? "今日学习提醒" : evt.Title;
                    string message = string.IsNullOrWhiteSpace(evt.Message)
                        ? "该来 CatchMoon 的自习室开始今天的学习啦！"
                        : evt.Message;
                    TrayController?.ShowNotification(title, message, "overview");
                    PlayNotificationChime();
                }

                break;
            }

            case BridgeEventKind.SaveFile:
            {
                string filename = string.IsNullOrWhiteSpace(evt.Filename) ? "CatchMoon-export.json" : evt.Filename;
                PresentSaveFileDialog(filename, evt.Content ?? string.Empty, evt.MimeType ?? string.Empty);
                break;
            }

            case BridgeEventKind.ToggleFloatingTimer:
                ToggleFloatingTimer();
                break;

            case BridgeEventKind.PageChanged:
                if (!string.IsNullOrWhiteSpace(evt.Page))
                {
                    CurrentPage = evt.Page;
                }

                break;
        }
    }

    private void RefreshSnapshotFromDisk()
    {
        _dailySettings = Persistence.LoadDailySettings();
        StudyData? studyData = Persistence.LoadStudyData();
        Snapshot = studyData is not null
            ? DesktopSnapshot.From(studyData, _dailySettings, DateTimeOffset.Now)
            : DesktopSnapshot.Placeholder;

        IsDark = Snapshot.Dark;
        ApplyThemeAcrossWindows(IsDark);
        TrayController?.UpdateStatus(Snapshot);
        SnapshotChanged?.Invoke(Snapshot, IsDark);
    }

    private void OnTick(object? sender, EventArgs e)
    {
        DateTimeOffset nowOffset = DateTimeOffset.Now;
        DateTime nowLocal = DateTime.Now;

        if (Snapshot.TimerRunning)
        {
            Snapshot = Snapshot.Ticking(nowOffset);
            SnapshotChanged?.Invoke(Snapshot, IsDark);
            TrayController?.UpdateStatus(Snapshot);

            if (Snapshot.TimerRemainingMs <= 0)
            {
                DispatchToWeb("completeTimerIfDue");

                string fallbackId = $"timer-{Snapshot.TimerEndMs}";
                if (Snapshot.TimerEndMs > 0 && _deliveredNotificationIds.Add(fallbackId))
                {
                    string title = $"{Snapshot.TimerModeTitle}已完成";
                    string detail;
                    if (!string.IsNullOrWhiteSpace(Snapshot.TimerLabel))
                    {
                        detail = $"已完成「{Snapshot.TimerLabel}」，休息一下继续加油吧。";
                    }
                    else if (!string.IsNullOrWhiteSpace(Snapshot.TimerSubjectName))
                    {
                        detail = $"「{Snapshot.TimerSubjectName}」番茄钟已结束，记得保存节奏。";
                    }
                    else
                    {
                        detail = $"本轮{Snapshot.TimerModeTitle}已结束，休息一下吧。";
                    }

                    TrayController?.ShowNotification(title, detail, "focus");
                    PlayNotificationChime();
                }
            }
        }

        // Background daily study reminder check (works even while main window is hidden in tray).
        string reminderTime = _dailySettings.Time ?? string.Empty;
        string shownDate = _dailySettings.ShownDate ?? string.Empty;
        if (!string.IsNullOrWhiteSpace(reminderTime)
            && DailyScheduleHelper.IsDueNow(reminderTime, shownDate, nowLocal))
        {
            string today = StudyDateUtils.DayKey(nowLocal);
            string dailyId = $"daily-{today}";

            TrySafe(() => Persistence.SaveDailyShownDate(today));
            _dailySettings = Persistence.LoadDailySettings();

            if (!string.Equals(_dailyNotifiedDate, today, StringComparison.Ordinal)
                && _deliveredNotificationIds.Add(dailyId))
            {
                _dailyNotifiedDate = today;
                string title = "今日学习提醒";
                string body = Snapshot.DaysUntilExam > 0
                    ? $"该来 CatchMoon 的自习室学习啦！距 {Snapshot.ExamYear} 考研还有 {Snapshot.DaysUntilExam} 天，今天也要加油。"
                    : "该来 CatchMoon 的自习室学习啦！保持专注节奏，今天也要加油。";

                TrayController?.ShowNotification(title, body, "overview");
                PlayNotificationChime();
            }
        }
    }

    private void ApplyThemeAcrossWindows(bool dark)
    {
        MainWindow?.ApplyTheme(dark);
        FloatingTimerWindow?.ApplyTheme(dark);
        TrayPopoverWindow?.ApplyTheme(dark);
        TrayController?.UpdateStatus(Snapshot);
        ThemeChanged?.Invoke(dark);
    }

    private void PresentSaveFileDialog(string filename, string content, string mimeType)
    {
        string ext = Path.GetExtension(filename).ToLowerInvariant();
        var dialog = new SaveFileDialog
        {
            FileName = filename,
            OverwritePrompt = true,
            AddExtension = true
        };

        if (ext == ".json" || mimeType.Contains("json", StringComparison.OrdinalIgnoreCase))
        {
            dialog.DefaultExt = ".json";
            dialog.Filter = "JSON 备份文件 (*.json)|*.json|所有文件 (*.*)|*.*";
        }
        else if (ext == ".ics" || mimeType.Contains("calendar", StringComparison.OrdinalIgnoreCase))
        {
            dialog.DefaultExt = ".ics";
            dialog.Filter = "日历文件 (*.ics)|*.ics|所有文件 (*.*)|*.*";
        }
        else if (!string.IsNullOrEmpty(ext))
        {
            string upper = ext.TrimStart('.').ToUpperInvariant();
            dialog.DefaultExt = ext;
            dialog.Filter = $"{upper} 文件 (*{ext})|*{ext}|所有文件 (*.*)|*.*";
        }
        else
        {
            dialog.Filter = "所有文件 (*.*)|*.*";
        }

        bool? result = MainWindow is { IsVisible: true }
            ? dialog.ShowDialog(MainWindow)
            : dialog.ShowDialog();

        if (result != true || string.IsNullOrWhiteSpace(dialog.FileName))
        {
            return;
        }

        try
        {
            File.WriteAllText(dialog.FileName, content, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        }
        catch (Exception ex)
        {
            WpfMessageBox.Show(
                $"无法保存文件：{ex.Message}",
                "保存失败",
                WpfMessageBoxButton.OK,
                WpfMessageBoxImage.Warning);
        }
    }

    private void DispatchToWeb(string action, string? arg = null)
    {
        RunOnUiThread(() =>
        {
            if (_isWebReady && MainWindow is not null)
            {
                MainWindow.DispatchToWeb(action, arg);
            }
            else
            {
                _pendingCommands.Add((action, arg));
            }
        });
    }

    // MARK: - Public Actions

    public void ShowMainWindow(string? navigateTo = null)
    {
        RunOnUiThread(() =>
        {
            MainWindow?.ShowAndFocus();
            if (!string.IsNullOrWhiteSpace(navigateTo))
            {
                Navigate(navigateTo);
            }
        });
    }

    public void Navigate(string page)
    {
        RunOnUiThread(() =>
        {
            CurrentPage = page;
            DispatchToWeb("navigate", page);
        });
    }

    public void OpenDialog(string kind)
    {
        RunOnUiThread(() =>
        {
            MainWindow?.ShowAndFocus();
            DispatchToWeb("openDialog", kind);
        });
    }

    public void ToggleTimer() => DispatchToWeb("toggleTimer");

    public void ResetTimer() => DispatchToWeb("resetTimer");

    public void ToggleTheme() => DispatchToWeb("toggleTheme");

    public void CheckInToday() => DispatchToWeb("checkInToday");

    public void ToggleFloatingTimer() => SetFloatingTimerVisible(!IsFloatingTimerVisible);

    public void SetFloatingTimerVisible(bool visible)
    {
        RunOnUiThread(() =>
        {
            IsFloatingTimerVisible = visible;
            if (visible)
            {
                FloatingTimerWindow?.ShowPanel();
            }
            else
            {
                FloatingTimerWindow?.HidePanel();
            }

            DispatchToWeb("setFloatingState", visible ? "true" : "false");
            TrayController?.UpdateStatus(Snapshot);
            FloatingVisibilityChanged?.Invoke(visible);
        });
    }

    public void ToggleAlwaysOnTop()
    {
        RunOnUiThread(() =>
        {
            IsAlwaysOnTop = !IsAlwaysOnTop;
            MainWindow?.SetAlwaysOnTop(IsAlwaysOnTop);
            AlwaysOnTopChanged?.Invoke(IsAlwaysOnTop);
        });
    }

    public void ZoomIn() => RunOnUiThread(() => MainWindow?.ZoomIn());

    public void ZoomOut() => RunOnUiThread(() => MainWindow?.ZoomOut());

    public void ResetZoom() => RunOnUiThread(() => MainWindow?.ResetZoom());

    public void ReloadWebView()
    {
        RunOnUiThread(() =>
        {
            _isWebReady = false;
            MainWindow?.ReloadWebView();
        });
    }

    public void OpenDataFolder()
    {
        TrySafe(() =>
        {
            Directory.CreateDirectory(Persistence.BaseDirectory);
            Process.Start(new ProcessStartInfo("explorer.exe", $"\"{Persistence.BaseDirectory}\"")
            {
                UseShellExecute = true
            });
        });
    }

    public void OpenGitHubRepository()
    {
        TrySafe(() =>
        {
            Process.Start(new ProcessStartInfo(GitHubRepositoryUrl)
            {
                UseShellExecute = true
            });
        });
    }

    public void QuitApp()
    {
        RunOnUiThread(() =>
        {
            IsQuitting = true;
            TrayPopoverWindow?.Hide();
            FloatingTimerWindow?.HidePanel();
            MainWindow?.Close();
            WpfApp.Current?.Shutdown();
        });
    }

    private void RunOnUiThread(Action action)
    {
        if (_dispatcher.CheckAccess())
        {
            action();
        }
        else
        {
            _dispatcher.BeginInvoke(action);
        }
    }

    private static void PlayNotificationChime()
    {
        TrySafe(() => SystemSounds.Asterisk.Play());
    }

    private static void TrySafe(Action action)
    {
        try
        {
            action();
        }
        catch
        {
            // Swallow non-fatal desktop helper errors.
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _tickTimer.Stop();
        _tickTimer.Tick -= OnTick;
    }
}
