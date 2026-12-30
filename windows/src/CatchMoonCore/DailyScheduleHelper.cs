using System.Globalization;
using System.Text.RegularExpressions;

namespace CatchMoonCore;

public static partial class DailyScheduleHelper
{
    [GeneratedRegex("^([01][0-9]|2[0-3]):([0-5][0-9])$", RegexOptions.CultureInvariant)]
    private static partial Regex HourMinuteRegex();

    public static (int Hour, int Minute)? ParseHourMinute(string? time)
    {
        if (string.IsNullOrEmpty(time) || time.Length != 5)
        {
            return null;
        }

        var match = HourMinuteRegex().Match(time);
        if (!match.Success)
        {
            return null;
        }

        var hour = int.Parse(match.Groups[1].ValueSpan, NumberStyles.None, CultureInfo.InvariantCulture);
        var minute = int.Parse(match.Groups[2].ValueSpan, NumberStyles.None, CultureInfo.InvariantCulture);
        return (hour, minute);
    }

    public static bool IsDueNow(string? reminderTime, string? shownDate, DateTime localNow)
    {
        var parsed = ParseHourMinute(reminderTime);
        if (parsed is null)
        {
            return false;
        }

        var today = StudyDateUtils.DayKey(localNow);
        if (string.Equals(shownDate, today, StringComparison.Ordinal))
        {
            return false;
        }

        var (hour, minute) = parsed.Value;
        return localNow.Hour > hour || (localNow.Hour == hour && localNow.Minute >= minute);
    }
}
