using System.Text;
using System.Text.Json;

namespace CatchMoonCore;

public sealed class PersistenceStore
{
    private const int MaxDailyBackups = 7;

    private static readonly UTF8Encoding Utf8NoBom = new(encoderShouldEmitUTF8Identifier: false);

    private static readonly JsonSerializerOptions ReadJsonOptions = new()
    {
        PropertyNameCaseInsensitive = true,
    };

    private static readonly JsonSerializerOptions WriteJsonOptions = new()
    {
        WriteIndented = true,
    };

    private readonly object _gate = new();

    public string BaseDirectory { get; }

    public string StudyDataPath => Path.Combine(BaseDirectory, "study-data.json");

    public string DailySettingsPath => Path.Combine(BaseDirectory, "daily-settings.json");

    public string BackupsDirectory => Path.Combine(BaseDirectory, "backups");

    public PersistenceStore(string? baseDirectory = null)
    {
        BaseDirectory = string.IsNullOrWhiteSpace(baseDirectory)
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "CatchMoon")
            : baseDirectory;
    }

    public string? LoadRawStudyData()
    {
        lock (_gate)
        {
            return LoadRawStudyDataCore();
        }
    }

    public void SaveRawStudyData(string rawJson)
    {
        ArgumentNullException.ThrowIfNull(rawJson);

        lock (_gate)
        {
            Directory.CreateDirectory(BaseDirectory);
            AtomicWriteAllText(StudyDataPath, rawJson);
            CreateRollingDailyBackupIfNeededCore(rawJson, StudyDateUtils.DayKey());
        }
    }

    public void RemoveStudyData()
    {
        lock (_gate)
        {
            if (File.Exists(StudyDataPath))
            {
                File.Delete(StudyDataPath);
            }
        }
    }

    public StudyData? LoadStudyData()
    {
        lock (_gate)
        {
            var raw = LoadRawStudyDataCore();
            if (string.IsNullOrWhiteSpace(raw))
            {
                return null;
            }

            try
            {
                return JsonSerializer.Deserialize<StudyData>(raw, ReadJsonOptions);
            }
            catch (JsonException)
            {
                return null;
            }
        }
    }

    public DailySettings LoadDailySettings()
    {
        lock (_gate)
        {
            return LoadDailySettingsCore();
        }
    }

    public void SaveDailyTime(string time)
    {
        lock (_gate)
        {
            var settings = LoadDailySettingsCore();
            settings.Time = time ?? "";
            SaveDailySettingsCore(settings);
        }
    }

    public void SaveDailyShownDate(string date)
    {
        lock (_gate)
        {
            var settings = LoadDailySettingsCore();
            settings.ShownDate = date ?? "";
            SaveDailySettingsCore(settings);
        }
    }

    public void CreateRollingDailyBackupIfNeeded(string rawJson, string today)
    {
        if (rawJson is null || string.IsNullOrWhiteSpace(today))
        {
            return;
        }

        lock (_gate)
        {
            CreateRollingDailyBackupIfNeededCore(rawJson, today);
        }
    }

    private string? LoadRawStudyDataCore()
    {
        if (!File.Exists(StudyDataPath))
        {
            return null;
        }

        try
        {
            return File.ReadAllText(StudyDataPath, Utf8NoBom);
        }
        catch (IOException)
        {
            return null;
        }
        catch (UnauthorizedAccessException)
        {
            return null;
        }
    }

    private DailySettings LoadDailySettingsCore()
    {
        if (!File.Exists(DailySettingsPath))
        {
            return new DailySettings();
        }

        try
        {
            var raw = File.ReadAllText(DailySettingsPath, Utf8NoBom);
            return JsonSerializer.Deserialize<DailySettings>(raw, ReadJsonOptions) ?? new DailySettings();
        }
        catch (IOException)
        {
            return new DailySettings();
        }
        catch (UnauthorizedAccessException)
        {
            return new DailySettings();
        }
        catch (JsonException)
        {
            return new DailySettings();
        }
    }

    private void SaveDailySettingsCore(DailySettings settings)
    {
        Directory.CreateDirectory(BaseDirectory);
        var json = JsonSerializer.Serialize(settings, WriteJsonOptions);
        AtomicWriteAllText(DailySettingsPath, json);
    }

    private void CreateRollingDailyBackupIfNeededCore(string rawJson, string today)
    {
        try
        {
            Directory.CreateDirectory(BackupsDirectory);
            var backupPath = Path.Combine(BackupsDirectory, $"CatchMoon-{today}.json");
            if (File.Exists(backupPath))
            {
                var existing = File.ReadAllText(backupPath, Utf8NoBom);
                if (string.Equals(existing, rawJson, StringComparison.Ordinal))
                {
                    PruneOldBackups();
                    return;
                }
            }

            AtomicWriteAllText(backupPath, rawJson);
            PruneOldBackups();
        }
        catch
        {
            // Rolling backups are best-effort and must never interrupt primary study saves.
        }
    }

    private void PruneOldBackups()
    {
        if (!Directory.Exists(BackupsDirectory))
        {
            return;
        }

        try
        {
            var dailyBackups = Directory
                .EnumerateFiles(BackupsDirectory, "CatchMoon-*.json", SearchOption.TopDirectoryOnly)
                .OrderByDescending(static path => Path.GetFileName(path) ?? "", StringComparer.Ordinal)
                .ToList();

            for (var i = MaxDailyBackups; i < dailyBackups.Count; i++)
            {
                try
                {
                    File.Delete(dailyBackups[i]);
                }
                catch
                {
                    // Ignore individual deletion failures during pruning.
                }
            }
        }
        catch
        {
            // Ignore directory enumeration errors during pruning.
        }
    }

    private static void AtomicWriteAllText(string targetPath, string content)
    {
        var directory = Path.GetDirectoryName(targetPath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var tempPath = $"{targetPath}.{Guid.NewGuid():N}.tmp";
        try
        {
            File.WriteAllText(tempPath, content, Utf8NoBom);
            File.Move(tempPath, targetPath, overwrite: true);
        }
        catch
        {
            try
            {
                if (File.Exists(tempPath))
                {
                    File.Delete(tempPath);
                }
            }
            catch
            {
                // Ignore temp file cleanup failures.
            }

            throw;
        }
    }
}
