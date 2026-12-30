using System.Globalization;
using System.Text.Json.Serialization;

namespace CatchMoonCore;

public static class SubjectCatalog
{
    public static readonly string[] Names = ["数学二", "英语二", "政治", "计算机 408"];
    public static readonly string[] ShortNames = ["数学二", "英语二", "政治", "408"];
    public static readonly string[] TimerModes = ["专注", "短休息", "长休息"];

    public static string Name(int index) =>
        (uint)index < (uint)Names.Length ? Names[index] : Names[0];

    public static string ShortName(int index) =>
        (uint)index < (uint)ShortNames.Length ? ShortNames[index] : ShortNames[0];

    public static string TimerModeTitle(int mode) =>
        (uint)mode < (uint)TimerModes.Length ? TimerModes[mode] : TimerModes[0];
}

public sealed record StudyPlan
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("subject")]
    public int Subject { get; set; }

    [JsonPropertyName("date")]
    public string Date { get; set; } = "";

    [JsonPropertyName("title")]
    public string Title { get; set; } = "";

    [JsonPropertyName("minutes")]
    public int Minutes { get; set; }

    [JsonPropertyName("done")]
    public bool Done { get; set; }

    [JsonPropertyName("sample")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? Sample { get; set; }
}

public sealed record StudyLog
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("subject")]
    public int Subject { get; set; }

    [JsonPropertyName("date")]
    public string Date { get; set; } = "";

    [JsonPropertyName("title")]
    public string Title { get; set; } = "";

    [JsonPropertyName("minutes")]
    public int Minutes { get; set; }

    [JsonPropertyName("focused")]
    public bool Focused { get; set; }

    [JsonPropertyName("sample")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? Sample { get; set; }
}

public sealed record StudyMistake
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("subject")]
    public int Subject { get; set; }

    [JsonPropertyName("date")]
    public string Date { get; set; } = "";

    [JsonPropertyName("title")]
    public string Title { get; set; } = "";

    [JsonPropertyName("reason")]
    public string Reason { get; set; } = "";

    [JsonPropertyName("solution")]
    public string Solution { get; set; } = "";

    [JsonPropertyName("mastered")]
    public bool Mastered { get; set; }

    [JsonPropertyName("sample")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? Sample { get; set; }
}

public sealed record StudyTopic
{
    [JsonPropertyName("total")]
    public int Total { get; set; }

    [JsonPropertyName("done")]
    public int Done { get; set; }

    [JsonPropertyName("sample")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? Sample { get; set; }
}

public sealed record StudyTimer
{
    [JsonPropertyName("mode")]
    public int Mode { get; set; }

    [JsonPropertyName("remaining")]
    public int Remaining { get; set; } = 25 * 60_000;

    [JsonPropertyName("end")]
    public long End { get; set; }

    [JsonPropertyName("subject")]
    public int Subject { get; set; }

    [JsonPropertyName("plan")]
    public string Plan { get; set; } = "";

    [JsonPropertyName("label")]
    public string Label { get; set; } = "";
}

public sealed record StudyData
{
    [JsonPropertyName("version")]
    public int Version { get; set; } = 1;

    [JsonPropertyName("name")]
    public string Name { get; set; } = "";

    [JsonPropertyName("exam")]
    public string Exam { get; set; } = "";

    [JsonPropertyName("dark")]
    public bool Dark { get; set; }

    [JsonPropertyName("estimated")]
    public bool Estimated { get; set; }

    [JsonPropertyName("plans")]
    public List<StudyPlan> Plans { get; set; } = [];

    [JsonPropertyName("logs")]
    public List<StudyLog> Logs { get; set; } = [];

    [JsonPropertyName("mistakes")]
    public List<StudyMistake> Mistakes { get; set; } = [];

    [JsonPropertyName("topics")]
    public List<List<StudyTopic>> Topics { get; set; } = [];

    [JsonPropertyName("checkins")]
    public List<string> Checkins { get; set; } = [];

    [JsonPropertyName("examples")]
    public List<string> Examples { get; set; } = [];

    [JsonPropertyName("lengths")]
    public List<int> Lengths { get; set; } = [25, 5, 15];

    [JsonPropertyName("timer")]
    public StudyTimer Timer { get; set; } = new();

    [JsonPropertyName("demo")]
    public bool Demo { get; set; }
}

public sealed record DailySettings
{
    [JsonPropertyName("time")]
    public string Time { get; set; } = "";

    [JsonPropertyName("shownDate")]
    public string ShownDate { get; set; } = "";

    [JsonConstructor]
    public DailySettings()
    {
    }

    public DailySettings(string time, string shownDate)
    {
        Time = time ?? "";
        ShownDate = shownDate ?? "";
    }
}

public static class StudyDateUtils
{
    public static string DayKey(DateTime? date = null)
    {
        var local = date ?? DateTime.Now;
        return local.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    public static int DaysBetween(string start, string end)
    {
        if (!TryParseDayKey(start, out var startDate) || !TryParseDayKey(end, out var endDate))
        {
            return 0;
        }

        return endDate.DayNumber - startDate.DayNumber;
    }

    public static int Streak(IEnumerable<string> days, string today)
    {
        if (days is null || !TryParseDayKey(today, out var todayDate))
        {
            return 0;
        }

        var daySet = new HashSet<DateOnly>();
        foreach (var day in days)
        {
            if (TryParseDayKey(day, out var parsed))
            {
                daySet.Add(parsed);
            }
        }

        var cursor = daySet.Contains(todayDate) ? todayDate : todayDate.AddDays(-1);
        var count = 0;
        while (daySet.Contains(cursor))
        {
            count++;
            cursor = cursor.AddDays(-1);
        }

        return count;
    }

    public static string FormatClock(int ms)
    {
        var clamped = Math.Max(0, ms);
        var totalSeconds = (int)Math.Ceiling(clamped / 1000.0);
        var minutes = totalSeconds / 60;
        var seconds = totalSeconds % 60;
        return string.Create(CultureInfo.InvariantCulture, $"{minutes:00}:{seconds:00}");
    }

    public static string FormatDuration(int minutes)
    {
        var clamped = Math.Max(0, minutes);
        var hours = clamped / 60;
        var remainder = clamped % 60;
        var hourPart = hours > 0
            ? string.Create(CultureInfo.InvariantCulture, $"{hours}小时")
            : "";
        var minutePart = remainder > 0 || clamped == 0
            ? string.Create(CultureInfo.InvariantCulture, $"{remainder}分钟")
            : "";
        return hourPart + minutePart;
    }

    private static bool TryParseDayKey(string? value, out DateOnly date)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            date = default;
            return false;
        }

        return DateOnly.TryParseExact(
            value,
            "yyyy-MM-dd",
            CultureInfo.InvariantCulture,
            DateTimeStyles.None,
            out date);
    }
}

public sealed record DesktopSnapshot
{
    public string UserName { get; init; } = "";
    public bool Dark { get; init; }
    public string ExamDate { get; init; } = "";
    public int ExamYear { get; init; }
    public int DaysUntilExam { get; init; }
    public int TodayStudyMinutes { get; init; }
    public int TodayPlansDone { get; init; }
    public int TodayPlansTotal { get; init; }
    public int TodayFocusCount { get; init; }
    public int StreakDays { get; init; }
    public bool CheckedInToday { get; init; }
    public int PendingMistakesCount { get; init; }
    public string DailyReminderTime { get; init; } = "";
    public int TimerMode { get; init; }
    public string TimerModeTitle { get; init; } = SubjectCatalog.TimerModes[0];
    public bool TimerRunning { get; init; }
    public bool TimerActive { get; init; }
    public int TimerRemainingMs { get; init; }
    public int TimerTotalMs { get; init; }
    public long TimerEndMs { get; init; }
    public string TimerSubjectName { get; init; } = SubjectCatalog.Names[0];
    public string TimerLabel { get; init; } = "";

    public static DesktopSnapshot Placeholder { get; } = new()
    {
        UserName = "小研同学",
        Dark = false,
        ExamDate = "2026-12-19",
        ExamYear = 2027,
        DaysUntilExam = 0,
        TodayStudyMinutes = 0,
        TodayPlansDone = 0,
        TodayPlansTotal = 0,
        TodayFocusCount = 0,
        StreakDays = 0,
        CheckedInToday = false,
        PendingMistakesCount = 0,
        DailyReminderTime = "",
        TimerMode = 0,
        TimerModeTitle = SubjectCatalog.TimerModes[0],
        TimerRunning = false,
        TimerActive = false,
        TimerRemainingMs = 25 * 60_000,
        TimerTotalMs = 25 * 60_000,
        TimerEndMs = 0,
        TimerSubjectName = SubjectCatalog.Names[0],
        TimerLabel = "",
    };

    public string FormattedClock => StudyDateUtils.FormatClock(TimerRemainingMs);

    public string FormattedStudyDuration => StudyDateUtils.FormatDuration(TodayStudyMinutes);

    public double TimerProgress =>
        Math.Clamp((double)TimerRemainingMs / Math.Max(1, TimerTotalMs), 0.0, 1.0);

    public static DesktopSnapshot From(StudyData data, DailySettings daily, DateTimeOffset? now = null)
    {
        ArgumentNullException.ThrowIfNull(data);
        daily ??= new DailySettings();

        var current = now ?? DateTimeOffset.Now;
        var today = StudyDateUtils.DayKey(current.DateTime);
        var nowMs = current.ToUnixTimeMilliseconds();

        var examDate = data.Exam ?? "";
        var examPrefixYear = examDate.Length >= 4
            && int.TryParse(examDate.AsSpan(0, 4), NumberStyles.None, CultureInfo.InvariantCulture, out var parsedYear)
            ? parsedYear
            : current.Year;
        var examYear = examPrefixYear + 1;
        var daysUntilExam = StudyDateUtils.DaysBetween(today, examDate);

        var logs = data.Logs ?? [];
        var todayStudyMinutes = 0;
        var todayFocusCount = 0;
        foreach (var log in logs)
        {
            if (string.Equals(log.Date, today, StringComparison.Ordinal))
            {
                todayStudyMinutes += log.Minutes;
                if (log.Focused)
                {
                    todayFocusCount++;
                }
            }
        }

        var plans = data.Plans ?? [];
        var todayPlansTotal = 0;
        var todayPlansDone = 0;
        foreach (var plan in plans)
        {
            if (string.Equals(plan.Date, today, StringComparison.Ordinal))
            {
                todayPlansTotal++;
                if (plan.Done)
                {
                    todayPlansDone++;
                }
            }
        }

        var checkins = data.Checkins ?? [];
        var examples = data.Examples ?? [];
        var checkedInToday = checkins.Contains(today, StringComparer.Ordinal)
            || examples.Contains(today, StringComparer.Ordinal);
        var streakDays = StudyDateUtils.Streak(checkins.Concat(examples), today);

        var mistakes = data.Mistakes ?? [];
        var pendingMistakesCount = 0;
        foreach (var mistake in mistakes)
        {
            if (!mistake.Mastered)
            {
                pendingMistakesCount++;
            }
        }

        var timer = data.Timer ?? new StudyTimer();
        var lengths = data.Lengths ?? [25, 5, 15];
        var timerMode = (uint)timer.Mode < (uint)SubjectCatalog.TimerModes.Length ? timer.Mode : 0;
        var lengthMinutes = (uint)timerMode < (uint)lengths.Count ? Math.Max(1, lengths[timerMode]) : 25;
        var timerTotalMs = lengthMinutes * 60_000;
        var timerRunning = timer.End > 0;
        var timerRemainingMs = timerRunning
            ? (int)Math.Clamp(timer.End - nowMs, 0L, int.MaxValue)
            : Math.Max(0, timer.Remaining);
        var timerActive = timerRunning || timerRemainingMs < timerTotalMs;

        return new DesktopSnapshot
        {
            UserName = data.Name ?? "",
            Dark = data.Dark,
            ExamDate = examDate,
            ExamYear = examYear,
            DaysUntilExam = daysUntilExam,
            TodayStudyMinutes = todayStudyMinutes,
            TodayPlansDone = todayPlansDone,
            TodayPlansTotal = todayPlansTotal,
            TodayFocusCount = todayFocusCount,
            StreakDays = streakDays,
            CheckedInToday = checkedInToday,
            PendingMistakesCount = pendingMistakesCount,
            DailyReminderTime = daily.Time ?? "",
            TimerMode = timerMode,
            TimerModeTitle = SubjectCatalog.TimerModeTitle(timerMode),
            TimerRunning = timerRunning,
            TimerActive = timerActive,
            TimerRemainingMs = timerRemainingMs,
            TimerTotalMs = timerTotalMs,
            TimerEndMs = timer.End,
            TimerSubjectName = SubjectCatalog.Name(timer.Subject),
            TimerLabel = timer.Label ?? "",
        };
    }

    public DesktopSnapshot Ticking(DateTimeOffset now)
    {
        if (!TimerRunning)
        {
            return this;
        }

        var remaining = (int)Math.Clamp(TimerEndMs - now.ToUnixTimeMilliseconds(), 0L, int.MaxValue);
        return this with { TimerRemainingMs = remaining };
    }
}
