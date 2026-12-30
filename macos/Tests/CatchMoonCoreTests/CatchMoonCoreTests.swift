import Foundation
import XCTest
import CatchMoonCore

final class CatchMoonCoreTests: XCTestCase {

    // MARK: - Helpers

    private func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("CatchMoonCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: base)
        }
        return base
    }

    private func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 12,
        minute: Int = 0,
        second: Int = 0
    ) -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .current
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return components.date!
    }

    private func makeSampleStudyJSON(
        today: String = "2026-10-15",
        exam: String = "2026-12-19",
        dark: Bool = true,
        timerEndMs: Int64 = 0,
        timerRemainingMs: Int = 1_500_000,
        checkins: [String] = ["2026-10-13", "2026-10-14", "2026-10-15"]
    ) -> String {
        let checkinsJSON = checkins.map { "\"\($0)\"" }.joined(separator: ",")
        return """
        {
          "version": 1,
          "name": "小研同学",
          "exam": "\(exam)",
          "dark": \(dark ? "true" : "false"),
          "estimated": true,
          "plans": [
            {"id": "p1", "subject": 0, "date": "\(today)", "title": "高数强化", "minutes": 90, "done": true},
            {"id": "p2", "subject": 1, "date": "\(today)", "title": "背诵词汇", "minutes": 30, "done": true},
            {"id": "p3", "subject": 3, "date": "\(today)", "title": "二叉树遍历", "minutes": 60, "done": false},
            {"id": "p4", "subject": 2, "date": "2026-10-14", "title": "昨日计划", "minutes": 45, "done": false}
          ],
          "logs": [
            {"id": "l1", "subject": 0, "date": "\(today)", "title": "高数强化", "minutes": 25, "focused": true},
            {"id": "l2", "subject": 3, "date": "\(today)", "title": "二叉树遍历", "minutes": 25, "focused": true},
            {"id": "l3", "subject": 1, "date": "\(today)", "title": "背诵词汇", "minutes": 40, "focused": false},
            {"id": "l4", "subject": 0, "date": "2026-10-14", "title": "昨日复习", "minutes": 120, "focused": true}
          ],
          "mistakes": [
            {"id": "m1", "subject": 3, "date": "\(today)", "title": "二叉树重建", "reason": "边界错", "solution": "定位根", "mastered": false},
            {"id": "m2", "subject": 0, "date": "2026-10-14", "title": "换元积分限", "reason": "忘换限", "solution": "同步换算", "mastered": false},
            {"id": "m3", "subject": 1, "date": "2026-10-12", "title": "阅读观点题", "reason": "漏转折", "solution": "看转折后", "mastered": true}
          ],
          "topics": [
            [{"total": 12, "done": 8}, {"total": 6, "done": 4}],
            [{"total": 30, "done": 18}, {"total": 20, "done": 12}, {"total": 10, "done": 4}, {"total": 10, "done": 5}],
            [{"total": 8, "done": 6}, {"total": 8, "done": 4}, {"total": 10, "done": 3}, {"total": 6, "done": 1}, {"total": 8, "done": 2}, {"total": 5, "done": 0}],
            [{"total": 8, "done": 7}, {"total": 7, "done": 4}, {"total": 6, "done": 1}, {"total": 6, "done": 1}]
          ],
          "checkins": [\(checkinsJSON)],
          "examples": [],
          "lengths": [25, 5, 15],
          "timer": {
            "mode": 0,
            "remaining": \(timerRemainingMs),
            "end": \(timerEndMs),
            "subject": 0,
            "plan": "p1",
            "label": "高数强化"
          },
          "demo": false
        }
        """
    }

    // MARK: - StudyDateUtils Tests

    func testStudyDateUtilsDayKey() {
        let date = makeDate(year: 2026, month: 3, day: 5)
        XCTAssertEqual(StudyDateUtils.dayKey(date), "2026-03-05")

        let yearEnd = makeDate(year: 2026, month: 12, day: 31)
        XCTAssertEqual(StudyDateUtils.dayKey(yearEnd), "2026-12-31")
    }

    func testStudyDateUtilsDaysBetween() {
        XCTAssertEqual(StudyDateUtils.daysBetween(start: "2026-10-15", end: "2026-10-15"), 0)
        XCTAssertEqual(StudyDateUtils.daysBetween(start: "2026-10-15", end: "2026-10-25"), 10)
        XCTAssertEqual(StudyDateUtils.daysBetween(start: "2026-10-25", end: "2026-10-15"), -10)
        XCTAssertEqual(StudyDateUtils.daysBetween(start: "2026-12-30", end: "2027-01-02"), 3)
    }

    func testStudyDateUtilsStreak() {
        // Today checked in: counts today and consecutive previous days
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-13", "2026-10-14", "2026-10-15"],
                today: "2026-10-15"
            ),
            3
        )

        // Yesterday checked in (today not yet checked): streak stays alive from yesterday
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-12", "2026-10-13", "2026-10-14"],
                today: "2026-10-15"
            ),
            3
        )

        // Gap breaks streak
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-10", "2026-10-11", "2026-10-14", "2026-10-15"],
                today: "2026-10-15"
            ),
            2
        )

        // Missing both today and yesterday yields 0
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-12", "2026-10-13"],
                today: "2026-10-15"
            ),
            0
        )

        // Empty list yields 0
        XCTAssertEqual(StudyDateUtils.streak(days: [], today: "2026-10-15"), 0)
    }

    func testStudyDateUtilsFormatClock() {
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 0), "00:00")
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 1), "00:01")
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 60_000), "01:00")
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 1_500_000), "25:00")
    }

    func testStudyDateUtilsFormatDuration() {
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 0), "0分钟")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 25), "25分钟")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 60), "1小时")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 90), "1小时30分钟")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 210), "3小时30分钟")
    }

    // MARK: - DesktopSnapshot Tests

    func testDesktopSnapshotFromDataAndTicking() throws {
        let now = makeDate(year: 2026, month: 10, day: 15, hour: 14, minute: 0, second: 0)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
        // 25 min timer (1_500_000ms) with 10 min (600_000ms) remaining
        let endMs = nowMs + 600_000

        let json = makeSampleStudyJSON(
            today: "2026-10-15",
            exam: "2026-12-19",
            dark: true,
            timerEndMs: endMs,
            timerRemainingMs: 600_000,
            checkins: ["2026-10-13", "2026-10-14", "2026-10-15"]
        )
        let studyData = try JSONDecoder().decode(StudyData.self, from: Data(json.utf8))
        let daily = DailySettings(time: "08:30", shownDate: "2026-10-15")

        let snapshot = DesktopSnapshot.from(data: studyData, daily: daily, now: now)

        XCTAssertEqual(snapshot.userName, "小研同学")
        XCTAssertTrue(snapshot.dark)
        XCTAssertEqual(snapshot.examYear, 2027)
        XCTAssertEqual(snapshot.daysUntilExam, 65)
        XCTAssertEqual(snapshot.todayStudyMinutes, 90) // 25 + 25 + 40
        XCTAssertEqual(snapshot.todayPlansDone, 2)
        XCTAssertEqual(snapshot.todayPlansTotal, 3)
        XCTAssertEqual(snapshot.todayFocusCount, 2)
        XCTAssertEqual(snapshot.streakDays, 3)
        XCTAssertTrue(snapshot.checkedInToday)
        XCTAssertEqual(snapshot.pendingMistakesCount, 2)
        XCTAssertTrue(snapshot.timerRunning)
        XCTAssertEqual(snapshot.timerRemainingMs, 600_000)
        XCTAssertEqual(snapshot.timerProgress, 0.4, accuracy: 0.001)

        // Advance clock by 5 minutes (300s) -> 5 minutes (300_000ms) remaining, 0.2 remaining progress
        let fiveMinutesLater = now.addingTimeInterval(300)
        let ticked = snapshot.ticking(at: fiveMinutesLater)
        XCTAssertTrue(ticked.timerRunning)
        XCTAssertEqual(ticked.timerRemainingMs, 300_000)
        XCTAssertEqual(ticked.timerProgress, 0.2, accuracy: 0.001)

        // Advance past timer end -> clamps cleanly to 0ms remaining
        let afterEnd = now.addingTimeInterval(700)
        let finished = snapshot.ticking(at: afterEnd)
        XCTAssertEqual(finished.timerRemainingMs, 0)
        XCTAssertEqual(finished.timerProgress, 0.0, accuracy: 0.001)
    }

    // MARK: - PersistenceStore Tests

    func testPersistenceStoreStudyJSONDailySettingsAndRollingBackups() throws {
        let tempDir = try makeTempDirectory()
        let store = PersistenceStore(baseDirectory: tempDir)

        // Initially empty
        XCTAssertNil(store.loadRawStudyData())
        XCTAssertNil(store.loadStudyData())
        XCTAssertEqual(store.loadDailySettings(), DailySettings(time: "", shownDate: ""))

        // Save and load raw study JSON + decode StudyData
        let json = makeSampleStudyJSON()
        try store.saveRawStudyData(json)

        XCTAssertEqual(store.loadRawStudyData(), json)
        let decoded = try XCTUnwrap(store.loadStudyData())
        XCTAssertEqual(decoded.name, "小研同学")
        XCTAssertEqual(decoded.exam, "2026-12-19")
        XCTAssertTrue(decoded.dark)
        XCTAssertEqual(decoded.plans.count, 4)

        // Save and load DailySettings (time & shownDate)
        try store.saveDailyTime("09:15")
        try store.saveDailyShownDate("2026-10-15")
        let loadedDaily = store.loadDailySettings()
        XCTAssertEqual(loadedDaily.time, "09:15")
        XCTAssertEqual(loadedDaily.shownDate, "2026-10-15")

        // Remove study data
        try store.removeStudyData()
        XCTAssertNil(store.loadRawStudyData())
        XCTAssertNil(store.loadStudyData())
    }

    func testPersistenceStoreRollingBackupRetentionPrunesToSevenDays() throws {
        let tempDir = try makeTempDirectory()
        let store = PersistenceStore(baseDirectory: tempDir)
        let json = makeSampleStudyJSON()

        // Create 10 consecutive daily backups
        for day in 1...10 {
            let dayKey = String(format: "2026-10-%02d", day)
            store.createRollingDailyBackupIfNeeded(rawJSON: json, today: dayKey)
        }

        let backupNames = try FileManager.default
            .contentsOfDirectory(at: store.backupsDirectoryURL, includingPropertiesForKeys: nil)
            .map(\.lastPathComponent)
            .sorted()

        XCTAssertEqual(backupNames.count, 7)
        XCTAssertEqual(
            backupNames,
            [
                "CatchMoon-2026-10-04.json",
                "CatchMoon-2026-10-05.json",
                "CatchMoon-2026-10-06.json",
                "CatchMoon-2026-10-07.json",
                "CatchMoon-2026-10-08.json",
                "CatchMoon-2026-10-09.json",
                "CatchMoon-2026-10-10.json",
            ]
        )
    }

    // MARK: - BundleSchemeHandler Tests

    func testBundleSchemeHandlerMimeTypes() {
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "html"), "text/html; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "js"), "application/javascript; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "css"), "text/css; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "png"), "image/png")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "webp"), "image/webp")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "json"), "application/json; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "unknownext"), "application/octet-stream")
    }

    func testBundleSchemeHandlerResolveFileURL() throws {
        let rootDir = try makeTempDirectory()
        let webDir = rootDir.appendingPathComponent("web", isDirectory: true)
        let iconsDir = webDir.appendingPathComponent("icons", isDirectory: true)
        try FileManager.default.createDirectory(at: iconsDir, withIntermediateDirectories: true)

        let indexFile = webDir.appendingPathComponent("index.html")
        try "<!doctype html><html></html>".write(to: indexFile, atomically: true, encoding: .utf8)

        let iconFile = iconsDir.appendingPathComponent("home.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: iconFile)

        // Create a secret file outside webDir to verify path traversal protection
        let secretFile = rootDir.appendingPathComponent("secret")
        try "top-secret".write(to: secretFile, atomically: true, encoding: .utf8)

        let handler = BundleSchemeHandler(webRoot: webDir)

        // "/" maps to index.html
        let rootURL = try XCTUnwrap(URL(string: "catchmoon://app/"))
        let resolvedRoot = try XCTUnwrap(handler.resolveFileURL(for: rootURL))
        XCTAssertEqual(
            resolvedRoot.standardizedFileURL.resolvingSymlinksInPath().path,
            indexFile.standardizedFileURL.resolvingSymlinksInPath().path
        )

        // "/icons/home.png" maps to the icon file
        let iconURL = try XCTUnwrap(URL(string: "catchmoon://app/icons/home.png"))
        let resolvedIcon = try XCTUnwrap(handler.resolveFileURL(for: iconURL))
        XCTAssertEqual(
            resolvedIcon.standardizedFileURL.resolvingSymlinksInPath().path,
            iconFile.standardizedFileURL.resolvingSymlinksInPath().path
        )

        // "../secret" traversal is blocked (both raw and percent-encoded)
        let traversalURL = try XCTUnwrap(URL(string: "catchmoon://app/../secret"))
        XCTAssertNil(handler.resolveFileURL(for: traversalURL))

        let encodedTraversalURL = try XCTUnwrap(URL(string: "catchmoon://app/%2e%2e/secret"))
        XCTAssertNil(handler.resolveFileURL(for: encodedTraversalURL))

        // Missing file returns nil
        let missingURL = try XCTUnwrap(URL(string: "catchmoon://app/does-not-exist.js"))
        XCTAssertNil(handler.resolveFileURL(for: missingURL))
    }

    // MARK: - DesktopBridgeScript Tests

    func testDesktopBridgeScriptDocumentStartAndEnd() {
        let initialStudyJSON = #"{"version":1,"name":"小研\"测试</script>"}"#
        let startScript = DesktopBridgeScript.makeDocumentStartScript(
            initialStudyJSON: initialStudyJSON,
            dailyTime: "08:30",
            dailyShownDate: "2026-10-15"
        )
        XCTAssertTrue(startScript.contains("yantu.22408.v1"))
        XCTAssertTrue(startScript.contains("catchmoon.daily.time.v1"))
        XCTAssertTrue(startScript.contains("catchmoon.daily.shown.v1"))
        XCTAssertTrue(startScript.contains("08:30"))
        XCTAssertTrue(startScript.contains("2026-10-15"))
        XCTAssertTrue(startScript.contains("applyRemoteStudy"))
        XCTAssertTrue(startScript.contains("writeStorageSilently"))
        // Verify closing script tags and quotes inside embedded JSON are safely escaped
        XCTAssertFalse(startScript.contains("</script>"))
        XCTAssertTrue(startScript.contains("<\\/script>"))

        let endScript = DesktopBridgeScript.makeDocumentEndScript()
        XCTAssertTrue(endScript.contains("catchmoon-desktop-css"))
        XCTAssertTrue(endScript.contains("toggleFloatingTimer"))
        XCTAssertTrue(endScript.contains("data-cm-float-btn"))
        XCTAssertTrue(endScript.contains("aside .brand"))
        XCTAssertTrue(endScript.contains("openCloudSync"))
    }

    func testDesktopBridgeScriptParseMessageAllVariantsAndInvalid() {
        XCTAssertEqual(
            DesktopBridgeScript.parseMessage(["type": "ready"]),
            .ready
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "storageSet",
                "key": "yantu.22408.v1",
                "value": "{\"version\":1}",
            ]),
            .storageSet(key: "yantu.22408.v1", value: "{\"version\":1}")
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "storageRemove",
                "key": "catchmoon.daily.time.v1",
            ]),
            .storageRemove(key: "catchmoon.daily.time.v1")
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "themeChanged",
                "dark": true,
            ]),
            .themeChanged(dark: true)
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "timerReminder",
                "id": "timer-1700000000000",
                "title": "专注完成",
                "message": "专注完成，已记录 25 分钟！",
                "kind": "focus",
            ]),
            .timerReminder(
                id: "timer-1700000000000",
                title: "专注完成",
                message: "专注完成，已记录 25 分钟！",
                kind: "focus"
            )
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "dailyReminder",
                "id": "daily-2026-10-15",
                "title": "每日学习提醒",
                "message": "到学习时间了，看看今天的计划吧。",
                "date": "2026-10-15",
            ]),
            .dailyReminder(
                id: "daily-2026-10-15",
                title: "每日学习提醒",
                message: "到学习时间了，看看今天的计划吧。",
                date: "2026-10-15"
            )
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "saveFile",
                "filename": "CatchMoon-daily.ics",
                "content": "BEGIN:VCALENDAR",
                "mimeType": "text/calendar",
            ]),
            .saveFile(
                filename: "CatchMoon-daily.ics",
                content: "BEGIN:VCALENDAR",
                mimeType: "text/calendar"
            )
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage(["type": "toggleFloatingTimer"]),
            .toggleFloatingTimer
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage(["type": "startWindowDrag"]),
            .startWindowDrag
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage(["type": "titlebarDoubleClick"]),
            .titlebarDoubleClick
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage([
                "type": "pageChanged",
                "page": "focus",
            ]),
            .pageChanged(page: "focus")
        )

        XCTAssertEqual(
            DesktopBridgeScript.parseMessage(["type": "openCloudSync"]),
            .openCloudSync
        )

        // Invalid inputs return nil
        XCTAssertNil(DesktopBridgeScript.parseMessage("not-a-dictionary"))
        XCTAssertNil(DesktopBridgeScript.parseMessage(123))
        XCTAssertNil(DesktopBridgeScript.parseMessage([:]))
        XCTAssertNil(DesktopBridgeScript.parseMessage(["type": "unknownEvent"]))
        XCTAssertNil(DesktopBridgeScript.parseMessage(["type": "storageSet", "key": "onlyKey"]))
        XCTAssertNil(DesktopBridgeScript.parseMessage(["type": "dailyReminder", "id": "d1", "title": "t", "message": "m"]))
    }

    func testDesktopBridgeScriptJSDispatchCommandEscaping() {
        let js = DesktopBridgeScript.jsDispatchCommand("navigate", arg: "focus\"'\\</script>")
        XCTAssertTrue(js.contains("window.__catchmoonDesktop.dispatch(\"navigate\""))
        XCTAssertTrue(js.contains("\\\""))
        XCTAssertTrue(js.contains("\\\\"))
        XCTAssertFalse(js.contains("</script>"))
        XCTAssertTrue(js.contains("<\\/script>"))

        let jsNilArg = DesktopBridgeScript.jsDispatchCommand("toggleTheme")
        XCTAssertTrue(jsNilArg.contains("dispatch(\"toggleTheme\", null)"))
    }

    // MARK: - NotificationScheduler Tests

    func testNotificationSchedulerParseHourMinute() {
        let morning = NotificationScheduler.parseHourMinute("08:30")
        XCTAssertEqual(morning?.hour, 8)
        XCTAssertEqual(morning?.minute, 30)

        let midnight = NotificationScheduler.parseHourMinute("00:00")
        XCTAssertEqual(midnight?.hour, 0)
        XCTAssertEqual(midnight?.minute, 0)

        let endOfDay = NotificationScheduler.parseHourMinute("23:59")
        XCTAssertEqual(endOfDay?.hour, 23)
        XCTAssertEqual(endOfDay?.minute, 59)

        XCTAssertNil(NotificationScheduler.parseHourMinute("24:00"))
        XCTAssertNil(NotificationScheduler.parseHourMinute("8:00"))
        XCTAssertNil(NotificationScheduler.parseHourMinute(""))
        XCTAssertNil(NotificationScheduler.parseHourMinute("abc"))
        XCTAssertNil(NotificationScheduler.parseHourMinute("12:60"))
    }

    func testNotificationSchedulerUnavailableInXCTestAndSafeCalls() {
        let scheduler = NotificationScheduler()
        XCTAssertFalse(scheduler.isAvailable)

        // Calling lifecycle/scheduling methods when unavailable must be safe no-ops
        scheduler.configure()
        scheduler.syncDailySchedule(time: "08:30")
        scheduler.syncDailySchedule(time: "")
    }

    // MARK: - CloudSyncConfig & CloudSyncStore Tests

    func testCloudSyncConfigNormalizedServerURLAndConnectionState() {
        let httpsConfig = CloudSyncConfig(
            serverURL: "  https://study.example.com///  ",
            token: "test-token-123"
        )
        XCTAssertEqual(httpsConfig.normalizedServerURL, "https://study.example.com")
        XCTAssertTrue(httpsConfig.isConnected)

        let httpSubpathConfig = CloudSyncConfig(
            serverURL: "http://localhost:8787/sync/",
            token: ""
        )
        XCTAssertEqual(httpSubpathConfig.normalizedServerURL, "http://localhost:8787/sync")
        XCTAssertFalse(httpSubpathConfig.isConnected)

        // Missing scheme, unsupported scheme, or empty host must normalize to ""
        XCTAssertEqual(CloudSyncConfig(serverURL: "study.example.com").normalizedServerURL, "")
        XCTAssertEqual(CloudSyncConfig(serverURL: "ftp://study.example.com").normalizedServerURL, "")
        XCTAssertEqual(CloudSyncConfig(serverURL: "https://").normalizedServerURL, "")
        XCTAssertEqual(CloudSyncConfig(serverURL: "   ").normalizedServerURL, "")
        XCTAssertFalse(CloudSyncConfig(serverURL: "study.example.com", token: "tok").isConnected)
    }

    func testCloudSyncStoreSaveLoadAndPosixPermissions() throws {
        let tempDir = try makeTempDirectory()

        // Missing file returns empty default config
        XCTAssertEqual(CloudSyncStore.load(from: tempDir), CloudSyncConfig())

        let saved = CloudSyncConfig(
            serverURL: "https://study.example.com",
            token: "sample-bearer-token-xyz",
            lastSyncedAt: 1_767_063_600,
            lastServerUpdatedMs: 1_767_063_600_123
        )
        try CloudSyncStore.save(saved, to: tempDir)

        let loaded = CloudSyncStore.load(from: tempDir)
        XCTAssertEqual(loaded, saved)

        // Verify POSIX 0600 permissions on cloud-sync.json
        let fileURL = CloudSyncStore.fileURL(in: tempDir)
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let permissions = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(permissions, 0o600)
    }

    func testCloudSyncConfigBackwardCompatibleDecodingWithoutLastServerUpdatedMs() throws {
        // Legacy cloud-sync.json missing lastServerUpdatedMs must decode cleanly with default 0
        let legacyJSON = """
        {
          "lastSyncedAt": 1767063600,
          "serverURL": "https://study.example.com",
          "token": "legacy-token-abc"
        }
        """
        let decoded = try JSONDecoder().decode(CloudSyncConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.serverURL, "https://study.example.com")
        XCTAssertEqual(decoded.token, "legacy-token-abc")
        XCTAssertEqual(decoded.lastSyncedAt, 1_767_063_600)
        XCTAssertEqual(decoded.lastServerUpdatedMs, 0)

        // Verify CloudSyncStore.load also handles legacy JSON files on disk
        let tempDir = try makeTempDirectory()
        let fileURL = CloudSyncStore.fileURL(in: tempDir)
        try legacyJSON.write(to: fileURL, atomically: true, encoding: .utf8)

        let loaded = CloudSyncStore.load(from: tempDir)
        XCTAssertEqual(loaded, decoded)
    }

    func testCloudSyncClientShouldApplyRemoteCombinations() {
        // force == true always applies regardless of timestamps
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 0, lastServerUpdatedMs: 0, force: true))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: -1, lastServerUpdatedMs: 1000, force: true))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 500, lastServerUpdatedMs: 1000, force: true))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1000, lastServerUpdatedMs: 1000, force: true))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1500, lastServerUpdatedMs: 1000, force: true))

        // force == false and serverUpdatedMs <= 0 always applies (legacy/unversioned server response)
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 0, lastServerUpdatedMs: 0, force: false))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 0, lastServerUpdatedMs: 1000, force: false))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: -50, lastServerUpdatedMs: 1000, force: false))

        // force == false and serverUpdatedMs > 0 applies only when strictly newer
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1001, lastServerUpdatedMs: 1000, force: false))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1, lastServerUpdatedMs: 0, force: false))
        XCTAssertFalse(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1000, lastServerUpdatedMs: 1000, force: false))
        XCTAssertFalse(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 999, lastServerUpdatedMs: 1000, force: false))
    }

    // MARK: - LoopbackAuthServer Tests

    func testLoopbackAuthServerBuildDesktopLoginURL() {
        let url = LoopbackAuthServer.buildDesktopLoginURL(
            serverURL: "https://study.example.com///",
            port: 54321,
            state: "state-abc-123"
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://study.example.com/api/auth/desktop-login?port=54321&state=state-abc-123"
        )

        XCTAssertNil(LoopbackAuthServer.buildDesktopLoginURL(serverURL: "study.example.com", port: 54321, state: "abc"))
        XCTAssertNil(LoopbackAuthServer.buildDesktopLoginURL(serverURL: "https://study.example.com", port: 0, state: "abc"))
        XCTAssertNil(LoopbackAuthServer.buildDesktopLoginURL(serverURL: "https://study.example.com", port: 54321, state: ""))
    }

    func testLoopbackAuthServerParseCallbackRequest() {
        let validHTTP = """
        GET /callback?token=tok_valid_999&state=expected-state-42 HTTP/1.1\r
        Host: 127.0.0.1:54321\r
        User-Agent: Test\r
        \r
        """
        XCTAssertEqual(
            LoopbackAuthServer.parseCallbackRequest(validHTTP, expectedState: "expected-state-42"),
            "tok_valid_999"
        )

        // Percent-encoded token
        let encodedHTTP = "GET /callback?state=s1&token=abc%2Bdef%2F123 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertEqual(
            LoopbackAuthServer.parseCallbackRequest(encodedHTTP, expectedState: "s1"),
            "abc+def/123"
        )

        // Wrong state
        let wrongStateHTTP = "GET /callback?token=tok_valid_999&state=wrong-state HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertNil(LoopbackAuthServer.parseCallbackRequest(wrongStateHTTP, expectedState: "expected-state-42"))

        // Missing token
        let missingTokenHTTP = "GET /callback?state=expected-state-42 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertNil(LoopbackAuthServer.parseCallbackRequest(missingTokenHTTP, expectedState: "expected-state-42"))

        // Empty token
        let emptyTokenHTTP = "GET /callback?token=&state=expected-state-42 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertNil(LoopbackAuthServer.parseCallbackRequest(emptyTokenHTTP, expectedState: "expected-state-42"))

        // Wrong path
        let wrongPathHTTP = "GET /other?token=tok&state=expected-state-42 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertNil(LoopbackAuthServer.parseCallbackRequest(wrongPathHTTP, expectedState: "expected-state-42"))

        // Non-GET method
        let postHTTP = "POST /callback?token=tok&state=expected-state-42 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertNil(LoopbackAuthServer.parseCallbackRequest(postHTTP, expectedState: "expected-state-42"))

        // Empty expected state
        XCTAssertNil(LoopbackAuthServer.parseCallbackRequest(validHTTP, expectedState: ""))
    }

    func testLoopbackAuthServerEndToEndCallback() async throws {
        final class ResultBox: @unchecked Sendable {
            private let lock = NSLock()
            var value: Result<String, Error>?
            func set(_ newValue: Result<String, Error>) {
                lock.lock()
                value = newValue
                lock.unlock()
            }
            func get() -> Result<String, Error>? {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }

        let server = LoopbackAuthServer(expectedState: "e2e-state-77")
        let tokenReceived = expectation(description: "Received callback token")
        let resultBox = ResultBox()

        let port = try server.start(timeoutSeconds: 10) { result in
            XCTAssertTrue(Thread.isMainThread)
            resultBox.set(result)
            tokenReceived.fulfill()
        }
        XCTAssertGreaterThan(port, 0)

        let callbackURL = try XCTUnwrap(
            URL(string: "http://127.0.0.1:\(port)/callback?token=session-token-ok&state=e2e-state-77")
        )
        let (data, response) = try await URLSession.shared.data(from: callbackURL)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 200)
        let html = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(html.contains("登录成功，可以关闭此标签页并返回 CatchMoon的自习室"))

        await fulfillment(of: [tokenReceived], timeout: 5.0)
        switch resultBox.get() {
        case .success(let token):
            XCTAssertEqual(token, "session-token-ok")
        default:
            XCTFail("Expected success token, got: \(String(describing: resultBox.get()))")
        }
    }
}
