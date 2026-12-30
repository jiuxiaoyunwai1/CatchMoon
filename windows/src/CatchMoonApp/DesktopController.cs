using System.Diagnostics;
using System.Globalization;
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
    public CloudSyncConfig CloudConfig { get; private set; }
    public bool IsDark { get; private set; }
    public bool IsFloatingTimerVisible { get; private set; }
    public bool IsAlwaysOnTop { get; private set; }
    public bool IsCloudAuthWaiting { get; private set; }
    public bool IsCloudSyncing { get; private set; }
    public string CloudStatusMessage { get; private set; } = string.Empty;
    public string CurrentPage { get; private set; } = "overview";
    public bool IsQuitting { get; set; }

    public MainWindow? MainWindow { get; set; }
    public TrayController? TrayController { get; set; }
    public FloatingTimerWindow? FloatingTimerWindow { get; set; }
    public TrayPopoverWindow? TrayPopoverWindow { get; set; }
    public CloudSyncWindow? CloudSyncWindow { get; set; }

    public event Action<DesktopSnapshot, bool>? SnapshotChanged;
    public event Action<bool>? ThemeChanged;
    public event Action<bool>? FloatingVisibilityChanged;
    public event Action<bool>? AlwaysOnTopChanged;
    public event Action? CloudSyncStateChanged;

    private readonly Dispatcher _dispatcher;
    private readonly DispatcherTimer _tickTimer;
    private readonly DispatcherTimer _cloudPushDebounceTimer;
    private readonly CancellationTokenSource _syncCts = new();
    private readonly HashSet<string> _deliveredNotificationIds = new(StringComparer.Ordinal);
    private readonly List<(string Action, string? Arg)> _pendingCommands = new();

    private DailySettings _dailySettings;
    private string _dailyNotifiedDate = string.Empty;
    private bool _isWebReady;
    private bool _isPullingOnReady;
    private bool _isPushInFlight;
    private bool _isPullInFlight;
    private DateTimeOffset _lastPullCheckUtc = DateTimeOffset.MinValue;
    private int _backgroundSyncTickCount;
    private bool _disposed;
    private string? _pendingCloudPushJson;
    private string? _lastSyncedJson;
    private DateTime _suppressCloudPushUntilUtc = DateTime.MinValue;
    private DateTime _lastCloudWindowToggleUtc = DateTime.MinValue;
    private CancellationTokenSource? _authCts;
    private LoopbackAuthListener? _activeAuthListener;

    public DesktopController(PersistenceStore? persistence = null)
    {
        _dispatcher = WpfApp.Current?.Dispatcher ?? Dispatcher.CurrentDispatcher;
        Persistence = persistence ?? new PersistenceStore();

        _dailySettings = Persistence.LoadDailySettings();
        CloudConfig = CloudSyncStore.Load(Persistence.BaseDirectory);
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

        _cloudPushDebounceTimer = new DispatcherTimer(DispatcherPriority.Normal, _dispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(900)
        };
        _cloudPushDebounceTimer.Tick += OnCloudPushDebounceTick;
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

                if (CloudConfig.IsConnected)
                {
                    _ = PullFromCloudAsync(force: true, silent: true, pushIfNoRemote: false, suppressPushDuringPull: true);
                }

                break;

            case BridgeEventKind.StorageSet:
            {
                string key = evt.Key ?? string.Empty;
                string value = evt.Value ?? string.Empty;

                if (string.Equals(key, DesktopBridgeScript.StudyStorageKey, StringComparison.Ordinal))
                {
                    string? previousRaw = Persistence.LoadRawStudyData();
                    TrySafe(() => Persistence.SaveRawStudyData(value));
                    RefreshSnapshotFromDisk();

                    if (_isWebReady
                        && !_isPullingOnReady
                        && CloudConfig.IsConnected
                        && DateTime.UtcNow >= _suppressCloudPushUntilUtc
                        && !string.Equals(value, previousRaw, StringComparison.Ordinal)
                        && !string.Equals(value, _lastSyncedJson, StringComparison.Ordinal))
                    {
                        ScheduleDebouncedCloudPush(value);
                    }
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
                        ? "该来 CatchMoon_Study 开始今天的学习啦！"
                        : evt.Message;
                    TrayController?.ShowNotification(title, message, "overview");
                    PlayNotificationChime();
                }

                break;
            }

            case BridgeEventKind.SaveFile:
            {
                string filename = string.IsNullOrWhiteSpace(evt.Filename) ? "CatchMoon_Study-export.json" : evt.Filename;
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

            case BridgeEventKind.OpenCloudSync:
                ToggleCloudSyncWindow();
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
                    ? $"该来 CatchMoon_Study 学习啦！距 {Snapshot.ExamYear} 考研还有 {Snapshot.DaysUntilExam} 天，今天也要加油。"
                    : "该来 CatchMoon_Study 学习啦！保持专注节奏，今天也要加油。";

                TrayController?.ShowNotification(title, body, "overview");
                PlayNotificationChime();
            }
        }

        // Periodic 60-second background cloud pull when connected.
        _backgroundSyncTickCount++;
        if (_backgroundSyncTickCount >= 60)
        {
            _backgroundSyncTickCount = 0;
            if (CloudConfig.IsConnected)
            {
                _ = PullFromCloudAsync(force: false);
            }
        }
    }

    private void ApplyThemeAcrossWindows(bool dark)
    {
        MainWindow?.ApplyTheme(dark);
        FloatingTimerWindow?.ApplyTheme(dark);
        TrayPopoverWindow?.ApplyTheme(dark);
        CloudSyncWindow?.ApplyTheme(dark);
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

            OnForegroundActivated();
        });
    }

    public void OnForegroundActivated()
    {
        RunOnUiThread(() =>
        {
            if (_disposed || !_isWebReady || !CloudConfig.IsConnected)
            {
                return;
            }

            _ = PullFromCloudAsync(force: false);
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

    public void ToggleCloudSyncWindow()
    {
        RunOnUiThread(() =>
        {
            if ((DateTime.UtcNow - _lastCloudWindowToggleUtc).TotalMilliseconds < 250)
            {
                return;
            }

            _lastCloudWindowToggleUtc = DateTime.UtcNow;

            CloudSyncWindow ??= new CloudSyncWindow(this);
            if (CloudSyncWindow.IsVisible)
            {
                CloudSyncWindow.HidePanel();
            }
            else
            {
                CloudSyncWindow.ShowPanel(MainWindow);
            }
        });
    }

    public string GetCloudStatusDisplayText()
    {
        if (!string.IsNullOrWhiteSpace(CloudStatusMessage))
        {
            return CloudStatusMessage;
        }

        if (IsCloudAuthWaiting)
        {
            return "请在浏览器中完成 Passkey 验证…";
        }

        if (CloudConfig.IsConnected)
        {
            return CloudConfig.LastSyncedAt > 0
                ? $"上次同步：{FormatSyncTimestamp(CloudConfig.LastSyncedAt)}"
                : "已连接私有云端服务，编辑记录后自动同步";
        }

        return "尚未连接私有云端服务";
    }

    public async Task StartCloudPasskeyLoginAsync(string serverUrlInput)
    {
        string normalized = new CloudSyncConfig { ServerUrl = serverUrlInput ?? string.Empty }.NormalizedServerUrl;
        if (string.IsNullOrEmpty(normalized))
        {
            CloudStatusMessage = "请输入有效的服务器地址（需以 https:// 或 http:// 开头）";
            CloudSyncStateChanged?.Invoke();
            return;
        }

        CancelCloudAuth();

        if (!string.Equals(CloudConfig.NormalizedServerUrl, normalized, StringComparison.OrdinalIgnoreCase))
        {
            CloudConfig.LastServerUpdatedMs = 0;
        }

        CloudConfig.ServerUrl = normalized;
        TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));

        LoopbackAuthListener? listener = null;
        CancellationTokenSource? authCts = null;

        try
        {
            listener = new LoopbackAuthListener();
            string? loginUrl = CloudSyncProtocol.BuildDesktopLoginUrl(normalized, listener.Port, listener.State);
            if (string.IsNullOrEmpty(loginUrl))
            {
                CloudStatusMessage = "无法构造登录链接，请检查服务器地址";
                CloudSyncStateChanged?.Invoke();
                return;
            }

            authCts = CancellationTokenSource.CreateLinkedTokenSource(_syncCts.Token);
            _activeAuthListener = listener;
            _authCts = authCts;
            IsCloudAuthWaiting = true;
            CloudStatusMessage = "已在浏览器中打开 Passkey 验证页面，请在 120 秒内完成验证…";
            CloudSyncStateChanged?.Invoke();

            Process.Start(new ProcessStartInfo(loginUrl)
            {
                UseShellExecute = true
            });

            string? token = await listener.WaitForTokenAsync(authCts.Token);

            if (_disposed)
            {
                return;
            }

            if (!string.IsNullOrWhiteSpace(token))
            {
                CloudConfig.ServerUrl = normalized;
                CloudConfig.Token = token;
                TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));

                IsCloudAuthWaiting = false;
                CloudStatusMessage = "Passkey 验证成功，正在同步云端数据…";
                CloudSyncStateChanged?.Invoke();

                await PullFromCloudAsync(force: true, silent: false, pushIfNoRemote: true);
            }
            else if (authCts.IsCancellationRequested)
            {
                CloudStatusMessage = "已取消浏览器验证";
            }
            else
            {
                CloudStatusMessage = "验证超时（120 秒），请重试";
            }
        }
        catch (Exception ex)
        {
            CloudStatusMessage = $"无法启动浏览器验证：{ex.Message}";
        }
        finally
        {
            if (ReferenceEquals(_activeAuthListener, listener))
            {
                _activeAuthListener = null;
            }

            if (ReferenceEquals(_authCts, authCts))
            {
                _authCts = null;
            }

            TrySafe(() => listener?.Dispose());
            TrySafe(() => authCts?.Dispose());

            IsCloudAuthWaiting = false;
            CloudSyncStateChanged?.Invoke();
        }
    }

    public void CancelCloudAuth()
    {
        try
        {
            _authCts?.Cancel();
        }
        catch
        {
            // Ignore cancellation race.
        }

        TrySafe(() => _activeAuthListener?.Dispose());
        _activeAuthListener = null;

        if (IsCloudAuthWaiting)
        {
            IsCloudAuthWaiting = false;
            CloudStatusMessage = "已取消浏览器验证";
            CloudSyncStateChanged?.Invoke();
        }
    }

    public async Task SyncCloudNowAsync()
    {
        if (!CloudConfig.IsConnected || IsCloudSyncing || _isPullInFlight || _isPushInFlight)
        {
            return;
        }

        if (!string.IsNullOrWhiteSpace(_pendingCloudPushJson))
        {
            _cloudPushDebounceTimer.Stop();
            string pending = _pendingCloudPushJson;
            _pendingCloudPushJson = null;
            await PushToCloudAsync(pending, silent: false);
            return;
        }

        await PullFromCloudAsync(force: true, silent: false, pushIfNoRemote: true);
    }

    public void OpenCloudWeb()
    {
        string url = CloudConfig.NormalizedServerUrl;
        if (string.IsNullOrEmpty(url))
        {
            return;
        }

        TrySafe(() =>
        {
            Process.Start(new ProcessStartInfo(url)
            {
                UseShellExecute = true
            });
        });
    }

    public void LogoutCloudSync()
    {
        CancelCloudAuth();
        _cloudPushDebounceTimer.Stop();
        _pendingCloudPushJson = null;
        _lastSyncedJson = null;

        CloudConfig.Token = string.Empty;
        CloudConfig.LastSyncedAt = 0;
        CloudConfig.LastServerUpdatedMs = 0;
        _lastPullCheckUtc = DateTimeOffset.MinValue;
        _backgroundSyncTickCount = 0;
        TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));

        CloudStatusMessage = "已退出云端登录（本地学习数据已保留）";
        CloudSyncStateChanged?.Invoke();
    }

    private void ScheduleDebouncedCloudPush(string rawJson)
    {
        _pendingCloudPushJson = rawJson;
        _cloudPushDebounceTimer.Stop();
        _cloudPushDebounceTimer.Start();
    }

    private void OnCloudPushDebounceTick(object? sender, EventArgs e)
    {
        _cloudPushDebounceTimer.Stop();
        if (_isPushInFlight)
        {
            _cloudPushDebounceTimer.Start();
            return;
        }

        string? payload = _pendingCloudPushJson;
        _pendingCloudPushJson = null;

        if (!string.IsNullOrWhiteSpace(payload) && CloudConfig.IsConnected)
        {
            _ = PushToCloudAsync(payload, silent: true);
        }
    }

    private async Task PullFromCloudAsync(
        bool force = false,
        bool silent = true,
        bool pushIfNoRemote = false,
        bool suppressPushDuringPull = false)
    {
        bool hasPendingLocalPush = _cloudPushDebounceTimer.IsEnabled || !string.IsNullOrWhiteSpace(_pendingCloudPushJson);
        if (!CloudConfig.IsConnected || _disposed || _isPullInFlight || _isPushInFlight || hasPendingLocalPush)
        {
            return;
        }

        DateTimeOffset nowUtc = DateTimeOffset.UtcNow;
        if (!force && (nowUtc - _lastPullCheckUtc).TotalSeconds < 10)
        {
            return;
        }

        _lastPullCheckUtc = nowUtc;
        _isPullInFlight = true;

        CloudSyncConfig configSnapshot = new()
        {
            ServerUrl = CloudConfig.ServerUrl,
            Token = CloudConfig.Token,
            LastSyncedAt = CloudConfig.LastSyncedAt,
            LastServerUpdatedMs = CloudConfig.LastServerUpdatedMs
        };

        if (suppressPushDuringPull)
        {
            _isPullingOnReady = true;
        }

        bool showSyncingUi = !silent;
        if (showSyncingUi)
        {
            IsCloudSyncing = true;
            CloudStatusMessage = "正在与云端同步…";
            CloudSyncStateChanged?.Invoke();
        }

        try
        {
            CloudPullResult result = await CloudSyncClient.PullAsync(configSnapshot, _syncCts.Token);
            if (_disposed || !string.Equals(CloudConfig.Token, configSnapshot.Token, StringComparison.Ordinal))
            {
                return;
            }

            // Do not overwrite local edits that were queued while this background pull was in flight.
            bool localEditQueuedDuringPull = _isPushInFlight
                || _cloudPushDebounceTimer.IsEnabled
                || !string.IsNullOrWhiteSpace(_pendingCloudPushJson);
            if (!force && localEditQueuedDuringPull)
            {
                return;
            }

            switch (result.Status)
            {
                case CloudPullStatus.Updated when !string.IsNullOrWhiteSpace(result.RawJson):
                {
                    if (!CloudSyncClient.ShouldApplyRemote(result.ServerUpdatedMs, CloudConfig.LastServerUpdatedMs, force))
                    {
                        break;
                    }

                    string remoteJson = result.RawJson;
                    string? localRaw = Persistence.LoadRawStudyData();

                    if (result.ServerUpdatedMs > CloudConfig.LastServerUpdatedMs)
                    {
                        CloudConfig.LastServerUpdatedMs = result.ServerUpdatedMs;
                    }

                    CloudConfig.LastSyncedAt = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
                    TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));
                    _lastSyncedJson = remoteJson;

                    if (!string.Equals(localRaw, remoteJson, StringComparison.Ordinal))
                    {
                        _suppressCloudPushUntilUtc = DateTime.UtcNow.AddSeconds(2);
                        _cloudPushDebounceTimer.Stop();
                        _pendingCloudPushJson = null;

                        TrySafe(() => Persistence.SaveRawStudyData(remoteJson));
                        RefreshSnapshotFromDisk();
                        if (_isWebReady)
                        {
                            DispatchToWeb("applyRemoteStudy", remoteJson);
                        }

                        CloudStatusMessage = $"已从云端更新（{FormatSyncTimestamp(CloudConfig.LastSyncedAt)}）";
                    }
                    else if (!silent)
                    {
                        CloudStatusMessage = $"云端已是最新（{FormatSyncTimestamp(CloudConfig.LastSyncedAt)}）";
                    }
                    else if (CloudStatusMessage.StartsWith("云端同步失败", StringComparison.Ordinal)
                        || CloudStatusMessage.StartsWith("无法连接", StringComparison.Ordinal))
                    {
                        CloudStatusMessage = string.Empty;
                    }

                    break;
                }

                case CloudPullStatus.NoRemoteData:
                {
                    if (pushIfNoRemote)
                    {
                        string? localRaw = Persistence.LoadRawStudyData();
                        if (!string.IsNullOrWhiteSpace(localRaw))
                        {
                            _isPullInFlight = false;
                            if (showSyncingUi)
                            {
                                IsCloudSyncing = false;
                            }

                            await PushToCloudAsync(localRaw, silent);
                            return;
                        }
                    }

                    if (!silent)
                    {
                        CloudStatusMessage = "云端暂无备份数据，编辑后将自动上传";
                    }

                    break;
                }

                case CloudPullStatus.Unauthorized:
                {
                    CloudConfig.Token = string.Empty;
                    CloudConfig.LastServerUpdatedMs = 0;
                    TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));
                    CloudStatusMessage = result.ErrorMessage ?? "云端登录状态已失效，请重新验证";
                    break;
                }

                default:
                {
                    if (!silent)
                    {
                        CloudStatusMessage = result.ErrorMessage ?? "云端同步失败，请稍后重试";
                    }

                    break;
                }
            }
        }
        finally
        {
            if (suppressPushDuringPull)
            {
                _isPullingOnReady = false;
            }

            _isPullInFlight = false;
            if (showSyncingUi)
            {
                IsCloudSyncing = false;
            }

            CloudSyncStateChanged?.Invoke();
        }
    }

    private async Task PushToCloudAsync(string rawJson, bool silent)
    {
        if (!CloudConfig.IsConnected || string.IsNullOrWhiteSpace(rawJson) || _disposed)
        {
            return;
        }

        CloudSyncConfig configSnapshot = new()
        {
            ServerUrl = CloudConfig.ServerUrl,
            Token = CloudConfig.Token,
            LastSyncedAt = CloudConfig.LastSyncedAt,
            LastServerUpdatedMs = CloudConfig.LastServerUpdatedMs
        };

        _isPushInFlight = true;
        IsCloudSyncing = true;
        if (!silent)
        {
            CloudStatusMessage = "正在上传本地学习数据…";
        }

        CloudSyncStateChanged?.Invoke();

        try
        {
            (bool ok, bool unauthorized, long updatedMs, string? error) = await CloudSyncClient.PushAsync(
                configSnapshot,
                rawJson,
                _syncCts.Token);

            if (_disposed || !string.Equals(CloudConfig.Token, configSnapshot.Token, StringComparison.Ordinal))
            {
                return;
            }

            if (ok)
            {
                _lastSyncedJson = rawJson;
                if (updatedMs > CloudConfig.LastServerUpdatedMs)
                {
                    CloudConfig.LastServerUpdatedMs = updatedMs;
                }

                CloudConfig.LastSyncedAt = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
                TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));
                CloudStatusMessage = $"已同步至云端（{FormatSyncTimestamp(CloudConfig.LastSyncedAt)}）";
            }
            else if (unauthorized)
            {
                CloudConfig.Token = string.Empty;
                CloudConfig.LastServerUpdatedMs = 0;
                TrySafe(() => CloudSyncStore.Save(CloudConfig, Persistence.BaseDirectory));
                CloudStatusMessage = error ?? "云端登录状态已失效，请重新验证";
            }
            else
            {
                CloudStatusMessage = error ?? "云端上传失败，请稍后重试";
            }
        }
        finally
        {
            _isPushInFlight = false;
            IsCloudSyncing = false;
            CloudSyncStateChanged?.Invoke();
        }
    }

    private static string FormatSyncTimestamp(double unixSeconds)
    {
        try
        {
            DateTimeOffset dt = DateTimeOffset.FromUnixTimeSeconds((long)unixSeconds).ToLocalTime();
            return dt.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);
        }
        catch
        {
            return "刚刚";
        }
    }

    public void QuitApp()
    {
        RunOnUiThread(() =>
        {
            IsQuitting = true;
            CancelCloudAuth();
            CloudSyncWindow?.HidePanel();
            CloudSyncWindow?.Close();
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
        _cloudPushDebounceTimer.Stop();
        _cloudPushDebounceTimer.Tick -= OnCloudPushDebounceTick;
        CancelCloudAuth();
        TrySafe(() => _syncCts.Cancel());
        TrySafe(() => _syncCts.Dispose());
    }
}
