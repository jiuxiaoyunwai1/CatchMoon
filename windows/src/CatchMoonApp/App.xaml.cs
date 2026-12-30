using System.Threading;
using System.Windows;
using WpfApp = System.Windows.Application;

namespace CatchMoonApp;

public partial class App : WpfApp
{
    private const string SingleInstanceMutexName = "CatchMoonStudyRoom_SingleInstance_Mutex";
    private const string ActivateEventName = "CatchMoonStudyRoom_Activate_Event";

    private Mutex? _singleInstanceMutex;
    private EventWaitHandle? _activateEvent;
    private ManualResetEventSlim? _shutdownSignal;
    private bool _ownsMutex;

    private DesktopController? _controller;
    private MainWindow? _mainWindow;
    private FloatingTimerWindow? _floatingTimerWindow;
    private TrayPopoverWindow? _trayPopoverWindow;
    private TrayController? _trayController;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _singleInstanceMutex = new Mutex(initiallyOwned: true, SingleInstanceMutexName, out bool createdNew);
        _ownsMutex = createdNew;

        if (!createdNew)
        {
            SignalExistingInstance();
            Shutdown(0);
            return;
        }

        _activateEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ActivateEventName);
        _shutdownSignal = new ManualResetEventSlim(false);
        StartActivationListener();

        _controller = new DesktopController();
        _mainWindow = new MainWindow(_controller);
        _floatingTimerWindow = new FloatingTimerWindow(_controller);
        _trayPopoverWindow = new TrayPopoverWindow(_controller);
        _trayController = new TrayController(_controller, _trayPopoverWindow);

        _controller.MainWindow = _mainWindow;
        _controller.FloatingTimerWindow = _floatingTimerWindow;
        _controller.TrayPopoverWindow = _trayPopoverWindow;
        _controller.TrayController = _trayController;

        MainWindow = _mainWindow;
        _trayController.UpdateStatus(_controller.Snapshot);

        bool startMinimized = e.Args.Any(arg =>
            string.Equals(arg, "--minimized", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(arg, "--tray", StringComparison.OrdinalIgnoreCase));

        if (!startMinimized)
        {
            _mainWindow.Show();
        }
    }

    private void StartActivationListener()
    {
        var listenerThread = new Thread(() =>
        {
            if (_activateEvent is null || _shutdownSignal is null)
            {
                return;
            }

            WaitHandle[] handles = { _activateEvent, _shutdownSignal.WaitHandle };
            while (true)
            {
                int index = WaitHandle.WaitAny(handles);
                if (index == 0)
                {
                    Dispatcher.BeginInvoke(() => _controller?.ShowMainWindow());
                }
                else
                {
                    break;
                }
            }
        })
        {
            IsBackground = true,
            Name = "CatchMoonSingleInstanceListener"
        };

        listenerThread.Start();
    }

    private static void SignalExistingInstance()
    {
        try
        {
            using EventWaitHandle existing = EventWaitHandle.OpenExisting(ActivateEventName);
            existing.Set();
        }
        catch
        {
            // Existing instance may still be initializing or shutting down.
        }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        if (_controller is not null)
        {
            _controller.IsQuitting = true;
        }

        try { _shutdownSignal?.Set(); } catch { }
        try { _trayController?.Dispose(); } catch { }
        try { _controller?.CloudSyncWindow?.Close(); } catch { }
        try { _trayPopoverWindow?.Close(); } catch { }
        try { _floatingTimerWindow?.Close(); } catch { }
        try { _controller?.Dispose(); } catch { }
        try { _activateEvent?.Dispose(); } catch { }
        try { _shutdownSignal?.Dispose(); } catch { }

        if (_singleInstanceMutex is not null)
        {
            try
            {
                if (_ownsMutex)
                {
                    _singleInstanceMutex.ReleaseMutex();
                }
            }
            catch
            {
                // Ignore if mutex was already released.
            }

            _singleInstanceMutex.Dispose();
            _singleInstanceMutex = null;
        }

        base.OnExit(e);
    }
}
