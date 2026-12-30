import Foundation

public enum SubjectCatalog {
    public static let names = ["数学二", "英语二", "政治", "计算机 408"]
    public static let shortNames = ["数学二", "英语二", "政治", "408"]
    public static let timerModes = ["专注", "短休息", "长休息"]

    public static func name(for index: Int) -> String {
        guard names.indices.contains(index) else { return names[0] }
        return names[index]
    }

    public static func shortName(for index: Int) -> String {
        guard shortNames.indices.contains(index) else { return shortNames[0] }
        return shortNames[index]
    }

    public static func timerModeTitle(for mode: Int) -> String {
        guard timerModes.indices.contains(mode) else { return timerModes[0] }
        return timerModes[mode]
    }
}

public struct StudyPlan: Codable, Equatable, Sendable {
    public var id: String
    public var subject: Int
    public var date: String
    public var title: String
    public var minutes: Int
    public var done: Bool
    public var sample: Bool?

    public init(
        id: String,
        subject: Int,
        date: String,
        title: String,
        minutes: Int,
        done: Bool,
        sample: Bool? = nil
    ) {
        self.id = id
        self.subject = subject
        self.date = date
        self.title = title
        self.minutes = minutes
        self.done = done
        self.sample = sample
    }
}

public struct StudyLog: Codable, Equatable, Sendable {
    public var id: String
    public var subject: Int
    public var date: String
    public var title: String
    public var minutes: Int
    public var focused: Bool
    public var sample: Bool?

    public init(
        id: String,
        subject: Int,
        date: String,
        title: String,
        minutes: Int,
        focused: Bool,
        sample: Bool? = nil
    ) {
        self.id = id
        self.subject = subject
        self.date = date
        self.title = title
        self.minutes = minutes
        self.focused = focused
        self.sample = sample
    }
}

public struct StudyMistake: Codable, Equatable, Sendable {
    public var id: String
    public var subject: Int
    public var date: String
    public var title: String
    public var reason: String
    public var solution: String
    public var mastered: Bool
    public var sample: Bool?

    public init(
        id: String,
        subject: Int,
        date: String,
        title: String,
        reason: String,
        solution: String,
        mastered: Bool,
        sample: Bool? = nil
    ) {
        self.id = id
        self.subject = subject
        self.date = date
        self.title = title
        self.reason = reason
        self.solution = solution
        self.mastered = mastered
        self.sample = sample
    }
}

public struct StudyTopic: Codable, Equatable, Sendable {
    public var total: Int
    public var done: Int
    public var sample: Bool?

    public init(total: Int, done: Int, sample: Bool? = nil) {
        self.total = total
        self.done = done
        self.sample = sample
    }
}

public struct StudyTimer: Codable, Equatable, Sendable {
    public var mode: Int
    public var remaining: Int
    public var end: Int64
    public var subject: Int
    public var plan: String
    public var label: String

    public init(
        mode: Int,
        remaining: Int,
        end: Int64,
        subject: Int,
        plan: String,
        label: String
    ) {
        self.mode = mode
        self.remaining = remaining
        self.end = end
        self.subject = subject
        self.plan = plan
        self.label = label
    }
}

public struct StudyData: Codable, Equatable, Sendable {
    public var version: Int
    public var name: String
    public var exam: String
    public var dark: Bool
    public var estimated: Bool
    public var plans: [StudyPlan]
    public var logs: [StudyLog]
    public var mistakes: [StudyMistake]
    public var topics: [[StudyTopic]]
    public var checkins: [String]
    public var examples: [String]
    public var lengths: [Int]
    public var timer: StudyTimer
    public var demo: Bool

    public init(
        version: Int,
        name: String,
        exam: String,
        dark: Bool,
        estimated: Bool,
        plans: [StudyPlan],
        logs: [StudyLog],
        mistakes: [StudyMistake],
        topics: [[StudyTopic]],
        checkins: [String],
        examples: [String],
        lengths: [Int],
        timer: StudyTimer,
        demo: Bool
    ) {
        self.version = version
        self.name = name
        self.exam = exam
        self.dark = dark
        self.estimated = estimated
        self.plans = plans
        self.logs = logs
        self.mistakes = mistakes
        self.topics = topics
        self.checkins = checkins
        self.examples = examples
        self.lengths = lengths
        self.timer = timer
        self.demo = demo
    }
}

public struct DailySettings: Codable, Equatable, Sendable {
    public var time: String
    public var shownDate: String

    public init(time: String = "", shownDate: String = "") {
        self.time = time
        self.shownDate = shownDate
    }
}

public enum StudyDateUtils {
    private static let gregorianUTC: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    public static func dayKey(_ date: Date = Date()) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func daysBetween(start: String, end: String) -> Int {
        guard let startDate = parseUTCDate(start), let endDate = parseUTCDate(end) else {
            return 0
        }
        return gregorianUTC.dateComponents([.day], from: startDate, to: endDate).day ?? 0
    }

    public static func streak(days: [String], today: String) -> Int {
        let daySet = Set(days)
        guard var cursor = daySet.contains(today) ? today : shift(today, byDays: -1) else {
            return 0
        }
        var count = 0
        while daySet.contains(cursor) {
            count += 1
            guard let previous = shift(cursor, byDays: -1) else { break }
            cursor = previous
        }
        return count
    }

    public static func formatClock(ms: Int) -> String {
        let clamped = max(0, ms)
        let totalSeconds = (clamped + 999) / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public static func formatDuration(minutes: Int) -> String {
        let clamped = max(0, minutes)
        let hours = clamped / 60
        let remainder = clamped % 60
        let hourPart = hours > 0 ? "\(hours)小时" : ""
        let minutePart = (remainder > 0 || clamped == 0) ? "\(remainder)分钟" : ""
        return hourPart + minutePart
    }

    private static func parseUTCDate(_ key: String) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4,
              parts[1].count == 2,
              parts[2].count == 2,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var components = DateComponents()
        components.calendar = gregorianUTC
        components.timeZone = gregorianUTC.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = 0
        components.minute = 0
        components.second = 0
        guard let date = gregorianUTC.date(from: components) else {
            return nil
        }
        let verified = gregorianUTC.dateComponents([.year, .month, .day], from: date)
        guard verified.year == year, verified.month == month, verified.day == day else {
            return nil
        }
        return date
    }

    private static func shift(_ key: String, byDays days: Int) -> String? {
        guard let date = parseUTCDate(key),
              let shifted = gregorianUTC.date(byAdding: .day, value: days, to: date) else {
            return nil
        }
        let components = gregorianUTC.dateComponents([.year, .month, .day], from: shifted)
        guard let year = components.year, let month = components.month, let day = components.day else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}

public struct DesktopSnapshot: Equatable, Sendable {
    public var userName: String
    public var dark: Bool
    public var examDate: String
    public var examYear: Int
    public var daysUntilExam: Int
    public var todayStudyMinutes: Int
    public var todayPlansDone: Int
    public var todayPlansTotal: Int
    public var todayFocusCount: Int
    public var streakDays: Int
    public var checkedInToday: Bool
    public var pendingMistakesCount: Int
    public var dailyReminderTime: String
    public var timerMode: Int
    public var timerModeTitle: String
    public var timerRunning: Bool
    public var timerActive: Bool
    public var timerRemainingMs: Int
    public var timerTotalMs: Int
    public var timerEndMs: Int64
    public var timerSubjectName: String
    public var timerLabel: String

    public init(
        userName: String,
        dark: Bool,
        examDate: String,
        examYear: Int,
        daysUntilExam: Int,
        todayStudyMinutes: Int,
        todayPlansDone: Int,
        todayPlansTotal: Int,
        todayFocusCount: Int,
        streakDays: Int,
        checkedInToday: Bool,
        pendingMistakesCount: Int,
        dailyReminderTime: String,
        timerMode: Int,
        timerModeTitle: String,
        timerRunning: Bool,
        timerActive: Bool,
        timerRemainingMs: Int,
        timerTotalMs: Int,
        timerEndMs: Int64,
        timerSubjectName: String,
        timerLabel: String
    ) {
        self.userName = userName
        self.dark = dark
        self.examDate = examDate
        self.examYear = examYear
        self.daysUntilExam = daysUntilExam
        self.todayStudyMinutes = todayStudyMinutes
        self.todayPlansDone = todayPlansDone
        self.todayPlansTotal = todayPlansTotal
        self.todayFocusCount = todayFocusCount
        self.streakDays = streakDays
        self.checkedInToday = checkedInToday
        self.pendingMistakesCount = pendingMistakesCount
        self.dailyReminderTime = dailyReminderTime
        self.timerMode = timerMode
        self.timerModeTitle = timerModeTitle
        self.timerRunning = timerRunning
        self.timerActive = timerActive
        self.timerRemainingMs = timerRemainingMs
        self.timerTotalMs = timerTotalMs
        self.timerEndMs = timerEndMs
        self.timerSubjectName = timerSubjectName
        self.timerLabel = timerLabel
    }

    public static let placeholder = DesktopSnapshot(
        userName: "小研同学",
        dark: false,
        examDate: "2026-12-19",
        examYear: 2027,
        daysUntilExam: 0,
        todayStudyMinutes: 0,
        todayPlansDone: 0,
        todayPlansTotal: 0,
        todayFocusCount: 0,
        streakDays: 0,
        checkedInToday: false,
        pendingMistakesCount: 0,
        dailyReminderTime: "",
        timerMode: 0,
        timerModeTitle: SubjectCatalog.timerModes[0],
        timerRunning: false,
        timerActive: false,
        timerRemainingMs: 25 * 60_000,
        timerTotalMs: 25 * 60_000,
        timerEndMs: 0,
        timerSubjectName: SubjectCatalog.names[0],
        timerLabel: ""
    )

    public var formattedClock: String {
        StudyDateUtils.formatClock(ms: timerRemainingMs)
    }

    public var formattedStudyDuration: String {
        StudyDateUtils.formatDuration(minutes: todayStudyMinutes)
    }

    public var timerProgress: Double {
        let ratio = Double(timerRemainingMs) / Double(max(1, timerTotalMs))
        return min(1.0, max(0.0, ratio))
    }

    public static func from(data: StudyData, daily: DailySettings, now: Date = Date()) -> DesktopSnapshot {
        let today = StudyDateUtils.dayKey(now)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())

        let examPrefixYear = Int(data.exam.prefix(4)) ?? Calendar.current.component(.year, from: now)
        let examYear = examPrefixYear + 1
        let daysUntilExam = StudyDateUtils.daysBetween(start: today, end: data.exam)

        let todayLogs = data.logs.filter { $0.date == today }
        let todayStudyMinutes = todayLogs.reduce(0) { $0 + $1.minutes }
        let todayFocusCount = todayLogs.reduce(0) { $0 + ($1.focused ? 1 : 0) }

        let todayPlans = data.plans.filter { $0.date == today }
        let todayPlansTotal = todayPlans.count
        let todayPlansDone = todayPlans.reduce(0) { $0 + ($1.done ? 1 : 0) }

        let checkDays = Array(Set(data.checkins + data.examples))
        let streakDays = StudyDateUtils.streak(days: checkDays, today: today)
        let checkedInToday = data.checkins.contains(today) || data.examples.contains(today)

        let pendingMistakesCount = data.mistakes.reduce(0) { $0 + ($1.mastered ? 0 : 1) }

        let timerMode = SubjectCatalog.timerModes.indices.contains(data.timer.mode) ? data.timer.mode : 0
        let modeMinutes = data.lengths.indices.contains(timerMode) ? max(1, data.lengths[timerMode]) : 25
        let timerTotalMs = modeMinutes * 60_000
        let timerRunning = data.timer.end > 0
        let timerRemainingMs: Int
        if timerRunning {
            timerRemainingMs = max(0, Int(data.timer.end - nowMs))
        } else {
            timerRemainingMs = max(0, data.timer.remaining)
        }
        let timerActive = timerRunning || data.timer.remaining != timerTotalMs

        return DesktopSnapshot(
            userName: data.name,
            dark: data.dark,
            examDate: data.exam,
            examYear: examYear,
            daysUntilExam: daysUntilExam,
            todayStudyMinutes: todayStudyMinutes,
            todayPlansDone: todayPlansDone,
            todayPlansTotal: todayPlansTotal,
            todayFocusCount: todayFocusCount,
            streakDays: streakDays,
            checkedInToday: checkedInToday,
            pendingMistakesCount: pendingMistakesCount,
            dailyReminderTime: daily.time,
            timerMode: timerMode,
            timerModeTitle: SubjectCatalog.timerModeTitle(for: timerMode),
            timerRunning: timerRunning,
            timerActive: timerActive,
            timerRemainingMs: timerRemainingMs,
            timerTotalMs: timerTotalMs,
            timerEndMs: data.timer.end,
            timerSubjectName: SubjectCatalog.name(for: data.timer.subject),
            timerLabel: data.timer.label
        )
    }

    public func ticking(at now: Date) -> DesktopSnapshot {
        guard timerRunning else { return self }
        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
        var copy = self
        copy.timerRemainingMs = max(0, Int(timerEndMs - nowMs))
        return copy
    }
}
