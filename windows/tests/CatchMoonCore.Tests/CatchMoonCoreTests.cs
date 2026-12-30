using System.Text.Json;
using CatchMoonCore;
using Xunit;

namespace CatchMoonCore.Tests;

public sealed class CatchMoonCoreTests : IDisposable
{
    private readonly string _tempRoot;

    public CatchMoonCoreTests()
    {
        _tempRoot = Path.Combine(
            Path.GetTempPath(),
            $"CatchMoonCoreTests-{Guid.NewGuid():N}");
        Directory.CreateDirectory(_tempRoot);
    }

    public void Dispose()
    {
        try
        {
            if (Directory.Exists(_tempRoot))
            {
                Directory.Delete(_tempRoot, recursive: true);
            }
        }
        catch
        {
            // Ignore best-effort temp directory cleanup errors.
        }
    }

    private string CreateTempSubdir(string name)
    {
        var dir = Path.Combine(_tempRoot, $"{name}-{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        return dir;
    }

    private static string MakeSampleStudyJson(
        string today = "2026-10-15",
        string exam = "2026-12-19",
        bool dark = true,
        long timerEndMs = 0,
        int timerRemainingMs = 1_500_000,
        string[]? checkins = null)
    {
        var days = checkins ?? new[] { "2026-10-13", "2026-10-14", "2026-10-15" };
        var checkinsJson = string.Join(",", days.Select(d => $"\"{d}\""));
        return $$"""
        {
          "version": 1,
          "name": "小研同学",
          "exam": "{{exam}}",
          "dark": {{(dark ? "true" : "false")}},
          "estimated": true,
          "plans": [
            {"id": "p1", "subject": 0, "date": "{{today}}", "title": "高数强化", "minutes": 90, "done": true},
            {"id": "p2", "subject": 1, "date": "{{today}}", "title": "背诵词汇", "minutes": 30, "done": true},
            {"id": "p3", "subject": 3, "date": "{{today}}", "title": "二叉树遍历", "minutes": 60, "done": false},
            {"id": "p4", "subject": 2, "date": "2026-10-14", "title": "昨日计划", "minutes": 45, "done": false}
          ],
          "logs": [
            {"id": "l1", "subject": 0, "date": "{{today}}", "title": "高数强化", "minutes": 25, "focused": true},
            {"id": "l2", "subject": 3, "date": "{{today}}", "title": "二叉树遍历", "minutes": 25, "focused": true},
            {"id": "l3", "subject": 1, "date": "{{today}}", "title": "背诵词汇", "minutes": 40, "focused": false},
            {"id": "l4", "subject": 0, "date": "2026-10-14", "title": "昨日复习", "minutes": 120, "focused": true}
          ],
          "mistakes": [
            {"id": "m1", "subject": 3, "date": "{{today}}", "title": "二叉树重建", "reason": "边界错", "solution": "定位根", "mastered": false},
            {"id": "m2", "subject": 0, "date": "2026-10-14", "title": "换元积分限", "reason": "忘换限", "solution": "同步换算", "mastered": false},
            {"id": "m3", "subject": 1, "date": "2026-10-12", "title": "阅读观点题", "reason": "漏转折", "solution": "看转折后", "mastered": true}
          ],
          "topics": [
            [{"total": 12, "done": 8}, {"total": 6, "done": 4}]
          ],
          "checkins": [{{checkinsJson}}],
          "examples": [],
          "lengths": [25, 5, 15],
          "timer": {
            "mode": 0,
            "remaining": {{timerRemainingMs}},
            "end": {{timerEndMs}},
            "subject": 0,
            "plan": "p1",
            "label": "高数强化"
          },
          "demo": false
        }
        """;
    }

    // MARK: - StudyDateUtils Tests

    [Fact]
    public void StudyDateUtils_DayKey_FormatsIsoDate()
    {
        Assert.Equal("2026-03-05", StudyDateUtils.DayKey(new DateTime(2026, 3, 5, 9, 30, 0)));
        Assert.Equal("2026-12-31", StudyDateUtils.DayKey(new DateTime(2026, 12, 31, 23, 59, 59)));
    }

    [Fact]
    public void StudyDateUtils_DaysBetween_ComputesSignedDifference()
    {
        Assert.Equal(0, StudyDateUtils.DaysBetween("2026-10-15", "2026-10-15"));
        Assert.Equal(10, StudyDateUtils.DaysBetween("2026-10-15", "2026-10-25"));
        Assert.Equal(-10, StudyDateUtils.DaysBetween("2026-10-25", "2026-10-15"));
        Assert.Equal(3, StudyDateUtils.DaysBetween("2026-12-30", "2027-01-02"));
        Assert.Equal(0, StudyDateUtils.DaysBetween("invalid", "2026-10-15"));
    }

    [Fact]
    public void StudyDateUtils_Streak_HandlesTodayYesterdayGapAndEmpty()
    {
        // Checked in today: counts today and consecutive previous days
        Assert.Equal(
            3,
            StudyDateUtils.Streak(new[] { "2026-10-13", "2026-10-14", "2026-10-15" }, "2026-10-15"));

        // Checked in yesterday (today pending): streak remains alive from yesterday
        Assert.Equal(
            3,
            StudyDateUtils.Streak(new[] { "2026-10-12", "2026-10-13", "2026-10-14" }, "2026-10-15"));

        // Gap breaks streak
        Assert.Equal(
            2,
            StudyDateUtils.Streak(new[] { "2026-10-10", "2026-10-11", "2026-10-14", "2026-10-15" }, "2026-10-15"));

        // Missing both today and yesterday yields 0
        Assert.Equal(
            0,
            StudyDateUtils.Streak(new[] { "2026-10-12", "2026-10-13" }, "2026-10-15"));

        // Empty collection yields 0
        Assert.Equal(0, StudyDateUtils.Streak(Array.Empty<string>(), "2026-10-15"));
    }

    [Theory]
    [InlineData(0, "00:00")]
    [InlineData(1, "00:01")]
    [InlineData(60_000, "01:00")]
    [InlineData(1_500_000, "25:00")]
    public void StudyDateUtils_FormatClock_FormatsMilliseconds(int ms, string expected)
    {
        Assert.Equal(expected, StudyDateUtils.FormatClock(ms));
    }

    [Theory]
    [InlineData(0, "0分钟")]
    [InlineData(25, "25分钟")]
    [InlineData(60, "1小时")]
    [InlineData(90, "1小时30分钟")]
    [InlineData(210, "3小时30分钟")]
    public void StudyDateUtils_FormatDuration_FormatsMinutes(int minutes, string expected)
    {
        Assert.Equal(expected, StudyDateUtils.FormatDuration(minutes));
    }

    // MARK: - DesktopSnapshot Tests

    [Fact]
    public void DesktopSnapshot_FromAndTicking_ComputesAllMetricsAndAdvancesClock()
    {
        var now = new DateTimeOffset(2026, 10, 15, 14, 0, 0, TimeSpan.FromHours(8));
        var nowMs = now.ToUnixTimeMilliseconds();
        // 25 min timer (1_500_000ms) with 10 min (600_000ms) remaining
        var endMs = nowMs + 600_000;

        var json = MakeSampleStudyJson(
            today: "2026-10-15",
            exam: "2026-12-19",
            dark: true,
            timerEndMs: endMs,
            timerRemainingMs: 600_000,
            checkins: new[] { "2026-10-13", "2026-10-14", "2026-10-15" });

        var studyData = JsonSerializer.Deserialize<StudyData>(json);
        Assert.NotNull(studyData);

        var daily = new DailySettings("08:30", "2026-10-15");
        var snapshot = DesktopSnapshot.From(studyData, daily, now);

        Assert.Equal("小研同学", snapshot.UserName);
        Assert.True(snapshot.Dark);
        Assert.Equal(2027, snapshot.ExamYear);
        Assert.Equal(65, snapshot.DaysUntilExam);
        Assert.Equal(90, snapshot.TodayStudyMinutes); // 25 + 25 + 40
        Assert.Equal(2, snapshot.TodayPlansDone);
        Assert.Equal(3, snapshot.TodayPlansTotal);
        Assert.Equal(2, snapshot.TodayFocusCount);
        Assert.Equal(3, snapshot.StreakDays);
        Assert.True(snapshot.CheckedInToday);
        Assert.Equal(2, snapshot.PendingMistakesCount);
        Assert.True(snapshot.TimerRunning);
        Assert.Equal(600_000, snapshot.TimerRemainingMs);
        Assert.Equal(0.4, snapshot.TimerProgress, precision: 3);

        // Advance clock by 5 minutes -> 300_000ms remaining, 0.2 progress
        var fiveMinutesLater = now.AddMinutes(5);
        var ticked = snapshot.Ticking(fiveMinutesLater);
        Assert.True(ticked.TimerRunning);
        Assert.Equal(300_000, ticked.TimerRemainingMs);
        Assert.Equal(0.2, ticked.TimerProgress, precision: 3);

        // Advance past timer end -> clamps cleanly to 0ms remaining
        var afterEnd = now.AddMinutes(12);
        var finished = snapshot.Ticking(afterEnd);
        Assert.Equal(0, finished.TimerRemainingMs);
        Assert.Equal(0.0, finished.TimerProgress, precision: 3);
    }

    // MARK: - PersistenceStore Tests

    [Fact]
    public void PersistenceStore_SaveLoadRemoveStudyDataAndDailySettings()
    {
        var dir = CreateTempSubdir("store");
        var store = new PersistenceStore(dir);

        // Initially empty
        Assert.Null(store.LoadRawStudyData());
        Assert.Null(store.LoadStudyData());
        Assert.Equal(new DailySettings("", ""), store.LoadDailySettings());

        // Save and load raw JSON + typed StudyData
        var json = MakeSampleStudyJson();
        store.SaveRawStudyData(json);

        Assert.Equal(json, store.LoadRawStudyData());
        var loaded = store.LoadStudyData();
        Assert.NotNull(loaded);
        Assert.Equal("小研同学", loaded.Name);
        Assert.Equal("2026-12-19", loaded.Exam);
        Assert.True(loaded.Dark);
        Assert.Equal(4, loaded.Plans.Count);

        // Save and load DailySettings
        store.SaveDailyTime("09:15");
        store.SaveDailyShownDate("2026-10-15");
        var daily = store.LoadDailySettings();
        Assert.Equal("09:15", daily.Time);
        Assert.Equal("2026-10-15", daily.ShownDate);

        // Remove study data
        store.RemoveStudyData();
        Assert.Null(store.LoadRawStudyData());
        Assert.Null(store.LoadStudyData());
    }

    [Fact]
    public void PersistenceStore_RollingDailyBackups_PrunesToSevenDays()
    {
        var dir = CreateTempSubdir("backups");
        var store = new PersistenceStore(dir);
        var json = MakeSampleStudyJson();

        for (var day = 1; day <= 10; day++)
        {
            store.CreateRollingDailyBackupIfNeeded(json, $"2026-10-{day:00}");
        }

        var files = Directory
            .GetFiles(store.BackupsDirectory, "*.json")
            .Select(path => Path.GetFileName(path)!)
            .OrderBy(name => name, StringComparer.Ordinal)
            .ToArray();

        var expected = new[]
        {
            "CatchMoon-2026-10-04.json",
            "CatchMoon-2026-10-05.json",
            "CatchMoon-2026-10-06.json",
            "CatchMoon-2026-10-07.json",
            "CatchMoon-2026-10-08.json",
            "CatchMoon-2026-10-09.json",
            "CatchMoon-2026-10-10.json",
        };

        Assert.Equal(7, files.Length);
        Assert.Equal(expected, files);
    }

    // MARK: - DailyScheduleHelper Tests

    [Theory]
    [InlineData("08:30", 8, 30)]
    [InlineData("00:00", 0, 0)]
    [InlineData("23:59", 23, 59)]
    public void DailyScheduleHelper_ParseHourMinute_ValidInputs(string input, int expectedHour, int expectedMinute)
    {
        var parsed = DailyScheduleHelper.ParseHourMinute(input);
        Assert.NotNull(parsed);
        Assert.Equal(expectedHour, parsed.Value.Hour);
        Assert.Equal(expectedMinute, parsed.Value.Minute);
    }

    [Theory]
    [InlineData("24:00")]
    [InlineData("8:00")]
    [InlineData("")]
    [InlineData("abc")]
    [InlineData("12:60")]
    [InlineData(null)]
    public void DailyScheduleHelper_ParseHourMinute_InvalidInputsReturnNull(string? input)
    {
        Assert.Null(DailyScheduleHelper.ParseHourMinute(input));
    }

    [Fact]
    public void DailyScheduleHelper_IsDueNow_EvaluatesTimeAndShownDate()
    {
        var beforeTime = new DateTime(2026, 10, 15, 8, 29, 0);
        var exactTime = new DateTime(2026, 10, 15, 8, 30, 0);
        var afterTime = new DateTime(2026, 10, 15, 9, 15, 0);

        // Before configured time -> false
        Assert.False(DailyScheduleHelper.IsDueNow("08:30", "", beforeTime));

        // At or after configured time and not yet shown today -> true
        Assert.True(DailyScheduleHelper.IsDueNow("08:30", "", exactTime));
        Assert.True(DailyScheduleHelper.IsDueNow("08:30", "2026-10-14", afterTime));

        // Already shown today -> false
        Assert.False(DailyScheduleHelper.IsDueNow("08:30", "2026-10-15", exactTime));
        Assert.False(DailyScheduleHelper.IsDueNow("08:30", "2026-10-15", afterTime));

        // Empty or invalid reminder time -> false
        Assert.False(DailyScheduleHelper.IsDueNow("", "", afterTime));
        Assert.False(DailyScheduleHelper.IsDueNow("24:00", "", afterTime));
    }

    // MARK: - DesktopBridgeScript Tests

    [Fact]
    public void DesktopBridgeScript_DocumentStartAndEndScripts_ContainExpectedHooks()
    {
        var rawStudy = """{"version":1,"name":"小研\"测试</script>"}""";
        var startScript = DesktopBridgeScript.MakeDocumentStartScript(rawStudy, "08:30", "2026-10-15");

        Assert.Contains("yantu.22408.v1", startScript);
        Assert.Contains("catchmoon.daily.time.v1", startScript);
        Assert.Contains("catchmoon.daily.shown.v1", startScript);
        Assert.Contains("window.chrome.webview", startScript);
        Assert.Contains("08:30", startScript);
        Assert.Contains("2026-10-15", startScript);
        Assert.Contains("applyRemoteStudy", startScript);
        Assert.DoesNotContain("</script>", startScript);

        var endScript = DesktopBridgeScript.MakeDocumentEndScript();
        Assert.Contains("catchmoon-desktop-css", endScript);
        Assert.Contains("toggleFloatingTimer", endScript);
        Assert.Contains("data-cm-float-btn", endScript);
        Assert.Contains("aside .brand", endScript);
        Assert.Contains("openCloudSync", endScript);
    }

    [Fact]
    public void DesktopBridgeScript_ParseMessageJson_ParsesAllNineVariants()
    {
        var ready = DesktopBridgeScript.ParseMessageJson("""{"type":"ready"}""");
        Assert.Equal(new BridgeEvent(BridgeEventKind.Ready), ready);

        var storageSet = DesktopBridgeScript.ParseMessageJson(
            """{"type":"storageSet","key":"yantu.22408.v1","value":"{\"version\":1}"}""");
        Assert.Equal(
            new BridgeEvent(BridgeEventKind.StorageSet, Key: "yantu.22408.v1", Value: """{"version":1}"""),
            storageSet);

        var storageRemove = DesktopBridgeScript.ParseMessageJson(
            """{"type":"storageRemove","key":"catchmoon.daily.time.v1"}""");
        Assert.Equal(
            new BridgeEvent(BridgeEventKind.StorageRemove, Key: "catchmoon.daily.time.v1"),
            storageRemove);

        var themeChanged = DesktopBridgeScript.ParseMessageJson(
            """{"type":"themeChanged","dark":true}""");
        Assert.Equal(
            new BridgeEvent(BridgeEventKind.ThemeChanged, Dark: true),
            themeChanged);

        var timerReminder = DesktopBridgeScript.ParseMessageJson(
            """{"type":"timerReminder","id":"timer-1","title":"专注完成","message":"专注完成，已记录 25 分钟！","kind":"focus"}""");
        Assert.Equal(
            new BridgeEvent(
                BridgeEventKind.TimerReminder,
                Id: "timer-1",
                Title: "专注完成",
                Message: "专注完成，已记录 25 分钟！",
                ReminderKind: "focus"),
            timerReminder);

        var dailyReminder = DesktopBridgeScript.ParseMessageJson(
            """{"type":"dailyReminder","id":"daily-2026-10-15","title":"每日学习提醒","message":"到学习时间了","date":"2026-10-15"}""");
        Assert.Equal(
            new BridgeEvent(
                BridgeEventKind.DailyReminder,
                Id: "daily-2026-10-15",
                Title: "每日学习提醒",
                Message: "到学习时间了",
                Date: "2026-10-15"),
            dailyReminder);

        var saveFile = DesktopBridgeScript.ParseMessageJson(
            """{"type":"saveFile","filename":"CatchMoon-daily.ics","content":"BEGIN:VCALENDAR","mimeType":"text/calendar"}""");
        Assert.Equal(
            new BridgeEvent(
                BridgeEventKind.SaveFile,
                Filename: "CatchMoon-daily.ics",
                Content: "BEGIN:VCALENDAR",
                MimeType: "text/calendar"),
            saveFile);

        var toggleFloat = DesktopBridgeScript.ParseMessageJson(
            """{"type":"toggleFloatingTimer"}""");
        Assert.Equal(new BridgeEvent(BridgeEventKind.ToggleFloatingTimer), toggleFloat);

        var pageChanged = DesktopBridgeScript.ParseMessageJson(
            """{"type":"pageChanged","page":"focus"}""");
        Assert.Equal(new BridgeEvent(BridgeEventKind.PageChanged, Page: "focus"), pageChanged);

        var openCloudSync = DesktopBridgeScript.ParseMessageJson(
            """{"type":"openCloudSync"}""");
        Assert.Equal(new BridgeEvent(BridgeEventKind.OpenCloudSync), openCloudSync);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("{not-json")]
    [InlineData("[]")]
    [InlineData("{}")]
    [InlineData("""{"type":"unknownEvent"}""")]
    [InlineData("""{"type":"storageSet","key":"onlyKey"}""")]
    [InlineData("""{"type":"storageRemove"}""")]
    [InlineData("""{"type":"themeChanged","dark":"yes"}""")]
    [InlineData("""{"type":"timerReminder","id":"t1","title":"t","message":"m"}""")]
    [InlineData("""{"type":"dailyReminder","id":"d1","title":"t","message":"m"}""")]
    [InlineData("""{"type":"saveFile","filename":"a.json"}""")]
    [InlineData("""{"type":"pageChanged"}""")]
    public void DesktopBridgeScript_ParseMessageJson_ReturnsNullForInvalidInputs(string json)
    {
        Assert.Null(DesktopBridgeScript.ParseMessageJson(json));
    }

    [Fact]
    public void DesktopBridgeScript_JsDispatchCommand_EscapesQuotesAndScriptTags()
    {
        var arg = """focus"'\</script>""";
        var js = DesktopBridgeScript.JsDispatchCommand("navigate", arg);

        Assert.StartsWith("window.__catchmoonDesktop?.dispatch(\"navigate\", ", js);
        Assert.EndsWith(");", js);
        Assert.DoesNotContain("</script>", js);
        Assert.DoesNotContain("""focus"'""", js);

        // Verify the embedded second argument is a valid JSON string literal that round-trips cleanly
        const string prefix = "window.__catchmoonDesktop?.dispatch(\"navigate\", ";
        var jsonArg = js.Substring(prefix.Length, js.Length - prefix.Length - 2);
        Assert.Equal(arg, JsonSerializer.Deserialize<string>(jsonArg));

        var jsNullArg = DesktopBridgeScript.JsDispatchCommand("toggleTheme");
        Assert.Equal("window.__catchmoonDesktop?.dispatch(\"toggleTheme\", null);", jsNullArg);
    }

    // MARK: - CloudSync Tests

    [Theory]
    [InlineData("https://study.example.com", "https://study.example.com")]
    [InlineData("  https://study.example.com///  ", "https://study.example.com")]
    [InlineData("http://localhost:8787/", "http://localhost:8787")]
    [InlineData("https://study.example.com/app/", "https://study.example.com/app")]
    [InlineData("study.example.com", "")]
    [InlineData("ftp://study.example.com", "")]
    [InlineData("https://", "")]
    [InlineData("", "")]
    [InlineData("   ", "")]
    public void CloudSyncConfig_NormalizedServerUrl_ValidatesAndTrims(string rawUrl, string expected)
    {
        var config = new CloudSyncConfig { ServerUrl = rawUrl };
        Assert.Equal(expected, config.NormalizedServerUrl);
    }

    [Fact]
    public void CloudSyncConfig_IsConnected_RequiresValidUrlAndToken()
    {
        Assert.False(new CloudSyncConfig().IsConnected);
        Assert.False(new CloudSyncConfig { ServerUrl = "https://study.example.com", Token = "" }.IsConnected);
        Assert.False(new CloudSyncConfig { ServerUrl = "invalid-url", Token = "tok_123" }.IsConnected);
        Assert.True(new CloudSyncConfig { ServerUrl = "https://study.example.com/", Token = "tok_123" }.IsConnected);
    }

    [Fact]
    public void CloudSyncStore_SaveAndLoad_RoundTripsAtomically()
    {
        var dir = CreateTempSubdir("cloud-sync");

        // Missing config returns default disconnected state
        var initial = CloudSyncStore.Load(dir);
        Assert.Equal("", initial.ServerUrl);
        Assert.Equal("", initial.Token);
        Assert.Equal(0, initial.LastSyncedAt);
        Assert.False(initial.IsConnected);

        // Save and reload
        var saved = new CloudSyncConfig
        {
            ServerUrl = "https://study.example.com/",
            Token = "sample-bearer-token",
            LastSyncedAt = 1_760_000_000,
            LastServerUpdatedMs = 1_760_000_000_123,
        };
        CloudSyncStore.Save(saved, dir);

        Assert.True(File.Exists(CloudSyncStore.ConfigPath(dir)));
        var loaded = CloudSyncStore.Load(dir);
        Assert.Equal("https://study.example.com/", loaded.ServerUrl);
        Assert.Equal("https://study.example.com", loaded.NormalizedServerUrl);
        Assert.Equal("sample-bearer-token", loaded.Token);
        Assert.Equal(1_760_000_000, loaded.LastSyncedAt);
        Assert.Equal(1_760_000_000_123, loaded.LastServerUpdatedMs);
        Assert.True(loaded.IsConnected);

        // Corrupt JSON falls back cleanly to empty config
        File.WriteAllText(CloudSyncStore.ConfigPath(dir), "{not valid json");
        var fallback = CloudSyncStore.Load(dir);
        Assert.False(fallback.IsConnected);
    }

    [Fact]
    public void CloudSyncConfig_BackwardCompatibleDeserialization_DefaultsLastServerUpdatedMsToZero()
    {
        var dir = CreateTempSubdir("cloud-sync-legacy");
        const string legacyJson = """
        {
          "serverUrl": "https://study.example.com",
          "token": "legacy-token",
          "lastSyncedAt": 1760000000
        }
        """;

        var deserialized = JsonSerializer.Deserialize<CloudSyncConfig>(legacyJson);
        Assert.NotNull(deserialized);
        Assert.Equal("https://study.example.com", deserialized.ServerUrl);
        Assert.Equal("legacy-token", deserialized.Token);
        Assert.Equal(1_760_000_000, deserialized.LastSyncedAt);
        Assert.Equal(0, deserialized.LastServerUpdatedMs);
        Assert.True(deserialized.IsConnected);

        File.WriteAllText(CloudSyncStore.ConfigPath(dir), legacyJson);
        var loaded = CloudSyncStore.Load(dir);
        Assert.Equal("https://study.example.com", loaded.ServerUrl);
        Assert.Equal("legacy-token", loaded.Token);
        Assert.Equal(1_760_000_000, loaded.LastSyncedAt);
        Assert.Equal(0, loaded.LastServerUpdatedMs);
    }

    [Theory]
    // force = true always applies regardless of timestamp ordering
    [InlineData(0L, 0L, true, true)]
    [InlineData(0L, 1_000L, true, true)]
    [InlineData(-1L, 1_000L, true, true)]
    [InlineData(500L, 1_000L, true, true)]
    [InlineData(1_000L, 1_000L, true, true)]
    [InlineData(2_000L, 1_000L, true, true)]
    // force = false: serverUpdatedMs <= 0 applies (legacy server without timestamp)
    [InlineData(0L, 0L, false, true)]
    [InlineData(0L, 1_000L, false, true)]
    [InlineData(-10L, 1_000L, false, true)]
    // force = false: older or equal server timestamp is skipped; newer applies
    [InlineData(500L, 1_000L, false, false)]
    [InlineData(1_000L, 1_000L, false, false)]
    [InlineData(1_001L, 1_000L, false, true)]
    [InlineData(1_000L, 0L, false, true)]
    public void CloudSyncClient_ShouldApplyRemote_EvaluatesTimestampAndForce(
        long serverUpdatedMs,
        long lastServerUpdatedMs,
        bool force,
        bool expected)
    {
        Assert.Equal(
            expected,
            CloudSyncClient.ShouldApplyRemote(serverUpdatedMs, lastServerUpdatedMs, force));
    }

    [Fact]
    public void CloudSyncProtocol_BuildDesktopLoginUrl_FormatsAndValidates()
    {
        var url = CloudSyncProtocol.BuildDesktopLoginUrl("  https://study.example.com/// ", 51234, "state_abc123");
        Assert.Equal("https://study.example.com/api/auth/desktop-login?port=51234&state=state_abc123", url);

        Assert.Null(CloudSyncProtocol.BuildDesktopLoginUrl("study.example.com", 51234, "state_abc"));
        Assert.Null(CloudSyncProtocol.BuildDesktopLoginUrl("https://study.example.com", 0, "state_abc"));
        Assert.Null(CloudSyncProtocol.BuildDesktopLoginUrl("https://study.example.com", 70000, "state_abc"));
        Assert.Null(CloudSyncProtocol.BuildDesktopLoginUrl("https://study.example.com", 51234, "   "));
    }

    [Fact]
    public void CloudSyncProtocol_ValidateCallbackQuery_EnforcesConstantTimeStateMatch()
    {
        Assert.Equal("tok_abc", CloudSyncProtocol.ValidateCallbackQuery("  tok_abc  ", "expected-state", "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery("tok_abc", "wrong-state", "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery("tok_abc", "short", "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery("", "expected-state", "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery("   ", "expected-state", "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery(null, "expected-state", "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery("tok_abc", null, "expected-state"));
        Assert.Null(CloudSyncProtocol.ValidateCallbackQuery("tok_abc", "expected-state", ""));
    }

    [Fact]
    public async Task LoopbackAuthListener_AcceptsValidCallbackAndRejectsWrongState()
    {
        using var listener = new LoopbackAuthListener("fixed-test-state");
        Assert.InRange(listener.Port, 1, 65535);

        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        var waitTask = listener.WaitForTokenAsync(cts.Token, TimeSpan.FromSeconds(5));

        using var client = new HttpClient();

        // Wrong state gets 400 and listener keeps waiting
        var badResponse = await client.GetAsync(
            $"http://127.0.0.1:{listener.Port}/callback?token=tok_bad&state=wrong-state",
            cts.Token);
        Assert.Equal(System.Net.HttpStatusCode.BadRequest, badResponse.StatusCode);

        // Matching state gets 200 with Chinese confirmation HTML and completes task with token
        var okResponse = await client.GetAsync(
            $"http://127.0.0.1:{listener.Port}/callback?token=tok_valid_123&state=fixed-test-state",
            cts.Token);
        Assert.Equal(System.Net.HttpStatusCode.OK, okResponse.StatusCode);
        var html = await okResponse.Content.ReadAsStringAsync(cts.Token);
        Assert.Contains("登录成功，可以关闭此标签页并返回 CatchMoon_Study", html);

        var receivedToken = await waitTask;
        Assert.Equal("tok_valid_123", receivedToken);
    }
}
