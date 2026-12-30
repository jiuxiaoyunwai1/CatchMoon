import Foundation
import XCTest
import CatchMoonIOSCore

private final class MockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ newHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        let currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class CatchMoonIOSCoreTests: XCTestCase {

    // MARK: - Helpers

    private func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("CatchMoonIOSCoreTests-\(UUID().uuidString)", isDirectory: true)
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

    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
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
        XCTAssertEqual(StudyDateUtils.daysBetween(start: "invalid", end: "2026-10-15"), 0)
    }

    func testStudyDateUtilsStreak() {
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-13", "2026-10-14", "2026-10-15"],
                today: "2026-10-15"
            ),
            3
        )
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-12", "2026-10-13", "2026-10-14"],
                today: "2026-10-15"
            ),
            3
        )
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-10", "2026-10-11", "2026-10-14", "2026-10-15"],
                today: "2026-10-15"
            ),
            2
        )
        XCTAssertEqual(
            StudyDateUtils.streak(
                days: ["2026-10-12", "2026-10-13"],
                today: "2026-10-15"
            ),
            0
        )
        XCTAssertEqual(StudyDateUtils.streak(days: [], today: "2026-10-15"), 0)
    }

    func testStudyDateUtilsFormatClockAndDuration() {
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 0), "00:00")
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 1), "00:01")
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 60_000), "01:00")
        XCTAssertEqual(StudyDateUtils.formatClock(ms: 1_500_000), "25:00")

        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 0), "0分钟")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 25), "25分钟")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 60), "1小时")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 90), "1小时30分钟")
        XCTAssertEqual(StudyDateUtils.formatDuration(minutes: 210), "3小时30分钟")
    }

    // MARK: - StudySnapshot Tests

    func testStudySnapshotPlaceholderAndFromDataAndTicking() throws {
        let placeholder = StudySnapshot.placeholder
        XCTAssertEqual(placeholder.formattedClock, "25:00")
        XCTAssertEqual(placeholder.formattedStudyDuration, "0分钟")
        XCTAssertEqual(placeholder.timerProgress, 1.0, accuracy: 0.001)

        let now = makeDate(year: 2026, month: 10, day: 15, hour: 14, minute: 0, second: 0)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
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

        let snapshot = StudySnapshot.from(data: studyData, daily: daily, now: now)

        XCTAssertEqual(snapshot.userName, "小研同学")
        XCTAssertTrue(snapshot.dark)
        XCTAssertEqual(snapshot.examYear, 2027)
        XCTAssertEqual(snapshot.daysUntilExam, 65)
        XCTAssertEqual(snapshot.todayStudyMinutes, 90)
        XCTAssertEqual(snapshot.formattedStudyDuration, "1小时30分钟")
        XCTAssertEqual(snapshot.todayPlansDone, 2)
        XCTAssertEqual(snapshot.todayPlansTotal, 3)
        XCTAssertEqual(snapshot.todayFocusCount, 2)
        XCTAssertEqual(snapshot.streakDays, 3)
        XCTAssertTrue(snapshot.checkedInToday)
        XCTAssertEqual(snapshot.pendingMistakesCount, 2)
        XCTAssertTrue(snapshot.timerRunning)
        XCTAssertEqual(snapshot.timerRemainingMs, 600_000)
        XCTAssertEqual(snapshot.formattedClock, "10:00")
        XCTAssertEqual(snapshot.timerProgress, 0.4, accuracy: 0.001)

        let fiveMinutesLater = now.addingTimeInterval(300)
        let ticked = snapshot.ticking(at: fiveMinutesLater)
        XCTAssertTrue(ticked.timerRunning)
        XCTAssertEqual(ticked.timerRemainingMs, 300_000)
        XCTAssertEqual(ticked.formattedClock, "05:00")
        XCTAssertEqual(ticked.timerProgress, 0.2, accuracy: 0.001)

        let afterEnd = now.addingTimeInterval(700)
        let finished = snapshot.ticking(at: afterEnd)
        XCTAssertEqual(finished.timerRemainingMs, 0)
        XCTAssertEqual(finished.formattedClock, "00:00")
        XCTAssertEqual(finished.timerProgress, 0.0, accuracy: 0.001)
    }

    // MARK: - PersistenceStore Tests

    func testPersistenceStoreDefaultDirectoryAndCRUD() throws {
        let defaultStore = PersistenceStore()
        XCTAssertEqual(defaultStore.baseDirectory.lastPathComponent, "CatchMoon")

        let tempDir = try makeTempDirectory()
        let store = PersistenceStore(baseDirectory: tempDir)

        XCTAssertNil(store.loadRawStudyData())
        XCTAssertNil(store.loadStudyData())
        XCTAssertEqual(store.loadDailySettings(), DailySettings(time: "", shownDate: ""))

        let json = makeSampleStudyJSON()
        try store.saveRawStudyData(json)

        XCTAssertEqual(store.loadRawStudyData(), json)
        let decoded = try XCTUnwrap(store.loadStudyData())
        XCTAssertEqual(decoded.name, "小研同学")
        XCTAssertEqual(decoded.exam, "2026-12-19")
        XCTAssertTrue(decoded.dark)
        XCTAssertEqual(decoded.plans.count, 4)

        try store.saveDailyTime("09:15")
        try store.saveDailyShownDate("2026-10-15")
        let loadedDaily = store.loadDailySettings()
        XCTAssertEqual(loadedDaily.time, "09:15")
        XCTAssertEqual(loadedDaily.shownDate, "2026-10-15")

        try store.removeStudyData()
        XCTAssertNil(store.loadRawStudyData())
        XCTAssertNil(store.loadStudyData())
    }

    func testPersistenceStoreRollingBackupRetentionPrunesToSevenDays() throws {
        let tempDir = try makeTempDirectory()
        let store = PersistenceStore(baseDirectory: tempDir)
        let json = makeSampleStudyJSON()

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
                "CatchMoon-2026-10-10.json"
            ]
        )
    }

    // MARK: - CloudSyncConfig & CloudSyncStore Tests

    func testCloudSyncConfigNormalizationAndBackwardCompatDecoding() throws {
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

        XCTAssertEqual(CloudSyncConfig(serverURL: "study.example.com").normalizedServerURL, "")
        XCTAssertEqual(CloudSyncConfig(serverURL: "ftp://study.example.com").normalizedServerURL, "")
        XCTAssertEqual(CloudSyncConfig(serverURL: "https://").normalizedServerURL, "")
        XCTAssertEqual(CloudSyncConfig(serverURL: "   ").normalizedServerURL, "")
        XCTAssertFalse(CloudSyncConfig(serverURL: "study.example.com", token: "tok").isConnected)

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
    }

    func testCloudSyncStoreSaveLoadPermissionsAndBackupExclusion() throws {
        let tempDir = try makeTempDirectory()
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

        let fileURL = CloudSyncStore.fileURL(in: tempDir)
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let permissions = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(permissions, 0o600)

        let resourceValues = try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true)

        let defaultDir = CloudSyncStore.defaultDirectory()
        XCTAssertEqual(defaultDir.lastPathComponent, "CatchMoon")
        let dirValues = try defaultDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(dirValues.isExcludedFromBackup, true)
    }

    // MARK: - MobileAuthProtocol Tests

    func testMobileAuthProtocolGenerateStateAndBuildURL() {
        let state1 = MobileAuthProtocol.generateState()
        let state2 = MobileAuthProtocol.generateState()
        XCTAssertEqual(state1.count, 32)
        XCTAssertEqual(state2.count, 32)
        XCTAssertNotEqual(state1, state2)
        XCTAssertTrue(state1.allSatisfy { $0.isHexDigit })

        let loginURL = MobileAuthProtocol.buildMobileLoginURL(
            serverURL: "https://study.example.com///",
            state: "state-abc-123"
        )
        XCTAssertEqual(
            loginURL?.absoluteString,
            "https://study.example.com/api/auth/desktop-login?scheme=catchmoon-auth&state=state-abc-123"
        )

        XCTAssertNil(MobileAuthProtocol.buildMobileLoginURL(serverURL: "study.example.com", state: "abc"))
        XCTAssertNil(MobileAuthProtocol.buildMobileLoginURL(serverURL: "https://study.example.com", state: ""))
    }

    func testMobileAuthProtocolParseCallbackURL() throws {
        let validURL = try XCTUnwrap(
            URL(string: "catchmoon-auth://callback?token=tok_valid_999&state=expected-state-42")
        )
        XCTAssertEqual(
            MobileAuthProtocol.parseCallbackURL(validURL, expectedState: "expected-state-42"),
            "tok_valid_999"
        )

        let encodedURL = try XCTUnwrap(
            URL(string: "catchmoon-auth://callback?state=s1&token=abc%2Bdef%2F123")
        )
        XCTAssertEqual(
            MobileAuthProtocol.parseCallbackURL(encodedURL, expectedState: "s1"),
            "abc+def/123"
        )

        let wrongScheme = try XCTUnwrap(
            URL(string: "other-scheme://callback?token=tok&state=expected-state-42")
        )
        XCTAssertNil(MobileAuthProtocol.parseCallbackURL(wrongScheme, expectedState: "expected-state-42"))

        let wrongHost = try XCTUnwrap(
            URL(string: "catchmoon-auth://other?token=tok&state=expected-state-42")
        )
        XCTAssertNil(MobileAuthProtocol.parseCallbackURL(wrongHost, expectedState: "expected-state-42"))

        let wrongState = try XCTUnwrap(
            URL(string: "catchmoon-auth://callback?token=tok&state=wrong-state")
        )
        XCTAssertNil(MobileAuthProtocol.parseCallbackURL(wrongState, expectedState: "expected-state-42"))

        let missingToken = try XCTUnwrap(
            URL(string: "catchmoon-auth://callback?state=expected-state-42")
        )
        XCTAssertNil(MobileAuthProtocol.parseCallbackURL(missingToken, expectedState: "expected-state-42"))

        let emptyToken = try XCTUnwrap(
            URL(string: "catchmoon-auth://callback?token=&state=expected-state-42")
        )
        XCTAssertNil(MobileAuthProtocol.parseCallbackURL(emptyToken, expectedState: "expected-state-42"))

        XCTAssertNil(MobileAuthProtocol.parseCallbackURL(validURL, expectedState: ""))
    }

    // MARK: - CloudSyncClient Tests

    func testCloudSyncClientShouldApplyRemoteCombinations() {
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 0, lastServerUpdatedMs: 0, force: true))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 500, lastServerUpdatedMs: 1000, force: true))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 0, lastServerUpdatedMs: 1000, force: false))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: -50, lastServerUpdatedMs: 1000, force: false))
        XCTAssertTrue(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1001, lastServerUpdatedMs: 1000, force: false))
        XCTAssertFalse(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 1000, lastServerUpdatedMs: 1000, force: false))
        XCTAssertFalse(CloudSyncClient.shouldApplyRemote(serverUpdatedMs: 999, lastServerUpdatedMs: 1000, force: false))
    }

    func testCloudSyncClientPullAndPushWithMockSession() async throws {
        defer { MockURLProtocol.setHandler(nil) }
        let session = makeMockSession()
        let config = CloudSyncConfig(
            serverURL: "https://study.example.com",
            token: "test-bearer-token"
        )

        MockURLProtocol.setHandler { request in
            XCTAssertEqual(request.url?.absoluteString, "https://study.example.com/api/sync")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-bearer-token")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["X-Sync-Updated-Ms": "1767063600456"]
            )!
            return (response, Data(#"{"version":1}"#.utf8))
        }
        let pullOK = await CloudSyncClient.pull(config: config, session: session)
        XCTAssertEqual(pullOK, .updated(#"{"version":1}"#, 1_767_063_600_456))

        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        let pullNoData = await CloudSyncClient.pull(config: config, session: session)
        XCTAssertEqual(pullNoData, .noRemoteData)

        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        let pullUnauth = await CloudSyncClient.pull(config: config, session: session)
        XCTAssertEqual(pullUnauth, .unauthorized)

        MockURLProtocol.setHandler { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-bearer-token")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"updatedMs":1767063600999}"#.utf8))
        }
        let pushOK = await CloudSyncClient.push(config: config, rawJSON: #"{"version":1}"#, session: session)
        switch pushOK {
        case .success(let updatedMs):
            XCTAssertEqual(updatedMs, 1_767_063_600_999)
        case .failure(let error):
            XCTFail("Expected push success, got error: \(error)")
        }
    }

    // MARK: - BundleSchemeHandler Tests

    func testBundleSchemeHandlerMimeTypesAndTraversalBlocking() throws {
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "html"), "text/html; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "js"), "application/javascript; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "css"), "text/css; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "png"), "image/png")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "webp"), "image/webp")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "json"), "application/json; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "ics"), "text/calendar; charset=utf-8")
        XCTAssertEqual(BundleSchemeHandler.mimeType(forPathExtension: "unknownext"), "application/octet-stream")

        let rootDir = try makeTempDirectory()
        let webDir = rootDir.appendingPathComponent("web", isDirectory: true)
        let iconsDir = webDir.appendingPathComponent("icons", isDirectory: true)
        try FileManager.default.createDirectory(at: iconsDir, withIntermediateDirectories: true)

        let indexFile = webDir.appendingPathComponent("index.html")
        try "<!doctype html><html></html>".write(to: indexFile, atomically: true, encoding: .utf8)

        let iconFile = iconsDir.appendingPathComponent("home.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: iconFile)

        let secretFile = rootDir.appendingPathComponent("secret")
        try "top-secret".write(to: secretFile, atomically: true, encoding: .utf8)

        let handler = BundleSchemeHandler(webRoot: webDir)

        let rootURL = try XCTUnwrap(URL(string: "catchmoon://app/"))
        let resolvedRoot = try XCTUnwrap(handler.resolveFileURL(for: rootURL))
        XCTAssertEqual(
            resolvedRoot.standardizedFileURL.resolvingSymlinksInPath().path,
            indexFile.standardizedFileURL.resolvingSymlinksInPath().path
        )

        let iconURL = try XCTUnwrap(URL(string: "catchmoon://app/icons/home.png"))
        let resolvedIcon = try XCTUnwrap(handler.resolveFileURL(for: iconURL))
        XCTAssertEqual(
            resolvedIcon.standardizedFileURL.resolvingSymlinksInPath().path,
            iconFile.standardizedFileURL.resolvingSymlinksInPath().path
        )

        let traversalURL = try XCTUnwrap(URL(string: "catchmoon://app/../secret"))
        XCTAssertNil(handler.resolveFileURL(for: traversalURL))

        let encodedTraversalURL = try XCTUnwrap(URL(string: "catchmoon://app/%2e%2e/secret"))
        XCTAssertNil(handler.resolveFileURL(for: encodedTraversalURL))

        let missingURL = try XCTUnwrap(URL(string: "catchmoon://app/does-not-exist.js"))
        XCTAssertNil(handler.resolveFileURL(for: missingURL))
    }

    // MARK: - MobileBridgeScript Tests

    func testMobileBridgeScriptDocumentStartAndEnd() {
        let initialStudyJSON = #"{"version":1,"name":"小研\"测试</script>"}"#
        let startScript = MobileBridgeScript.makeDocumentStartScript(
            initialStudyJSON: initialStudyJSON,
            dailyTime: "08:30",
            dailyShownDate: "2026-10-15"
        )
        XCTAssertTrue(startScript.contains("yantu.22408.v1"))
        XCTAssertTrue(startScript.contains("catchmoon.daily.time.v1"))
        XCTAssertTrue(startScript.contains("catchmoon.daily.shown.v1"))
        XCTAssertTrue(startScript.contains("08:30"))
        XCTAssertTrue(startScript.contains("2026-10-15"))
        XCTAssertTrue(startScript.contains("window.__catchmoonMobile"))
        XCTAssertTrue(startScript.contains("applyRemoteStudy"))
        XCTAssertTrue(startScript.contains("setKeepAwakeState"))
        XCTAssertTrue(startScript.contains("writeStorageSilently"))
        XCTAssertFalse(startScript.contains("</script>"))
        XCTAssertTrue(startScript.contains("<\\/script>"))

        let endScript = MobileBridgeScript.makeDocumentEndScript()
        XCTAssertTrue(endScript.contains("cm-ios"))
        XCTAssertTrue(endScript.contains("catchmoon-ios-css"))
        XCTAssertTrue(endScript.contains("safe-area-inset-top"))
        XCTAssertTrue(endScript.contains("safe-area-inset-bottom"))
        XCTAssertTrue(endScript.contains("safe-area-inset-left"))
        XCTAssertTrue(endScript.contains("safe-area-inset-right"))
        XCTAssertTrue(endScript.contains("data-cm-awake-btn"))
        XCTAssertTrue(endScript.contains("toggleKeepAwake"))
        XCTAssertTrue(endScript.contains("aside .brand"))
        XCTAssertTrue(endScript.contains("openCloudSync"))
        XCTAssertTrue(endScript.contains("cm-awake-btn.active-awake"))
    }

    func testMobileBridgeScriptParseMessageAndJSDispatchEscaping() {
        XCTAssertEqual(MobileBridgeScript.parseMessage(["type": "ready"]), .ready)
        XCTAssertEqual(
            MobileBridgeScript.parseMessage(["type": "storageSet", "key": "yantu.22408.v1", "value": "{}"]),
            .storageSet(key: "yantu.22408.v1", value: "{}")
        )
        XCTAssertEqual(
            MobileBridgeScript.parseMessage(["type": "storageRemove", "key": "catchmoon.daily.time.v1"]),
            .storageRemove(key: "catchmoon.daily.time.v1")
        )
        XCTAssertEqual(
            MobileBridgeScript.parseMessage(["type": "themeChanged", "dark": true]),
            .themeChanged(dark: true)
        )
        XCTAssertEqual(
            MobileBridgeScript.parseMessage([
                "type": "timerReminder",
                "id": "timer-1",
                "title": "专注完成",
                "message": "已记录 25 分钟",
                "kind": "focus"
            ]),
            .timerReminder(id: "timer-1", title: "专注完成", message: "已记录 25 分钟", kind: "focus")
        )
        XCTAssertEqual(
            MobileBridgeScript.parseMessage([
                "type": "dailyReminder",
                "id": "daily-1",
                "title": "每日学习提醒",
                "message": "到学习时间了",
                "date": "2026-10-15"
            ]),
            .dailyReminder(id: "daily-1", title: "每日学习提醒", message: "到学习时间了", date: "2026-10-15")
        )
        XCTAssertEqual(
            MobileBridgeScript.parseMessage([
                "type": "saveFile",
                "filename": "CatchMoon-backup.json",
                "content": "{}",
                "mimeType": "application/json"
            ]),
            .saveFile(filename: "CatchMoon-backup.json", content: "{}", mimeType: "application/json")
        )
        XCTAssertEqual(MobileBridgeScript.parseMessage(["type": "openCloudSync"]), .openCloudSync)
        XCTAssertEqual(MobileBridgeScript.parseMessage(["type": "toggleKeepAwake"]), .toggleKeepAwake)
        XCTAssertEqual(
            MobileBridgeScript.parseMessage(["type": "pageChanged", "page": "focus"]),
            .pageChanged(page: "focus")
        )

        XCTAssertNil(MobileBridgeScript.parseMessage("invalid"))
        XCTAssertNil(MobileBridgeScript.parseMessage([:]))
        XCTAssertNil(MobileBridgeScript.parseMessage(["type": "unknown"]))
        XCTAssertNil(MobileBridgeScript.parseMessage(["type": "storageSet", "key": "onlyKey"]))

        let js = MobileBridgeScript.jsDispatchCommand("navigate", arg: "focus\"'\\</script>\u{2028}")
        XCTAssertTrue(js.contains("window.__catchmoonMobile.dispatch(\"navigate\""))
        XCTAssertTrue(js.contains("\\\""))
        XCTAssertTrue(js.contains("\\\\"))
        XCTAssertFalse(js.contains("</script>"))
        XCTAssertTrue(js.contains("<\\/script>"))
        XCTAssertTrue(js.contains("\\u2028"))

        let jsNilArg = MobileBridgeScript.jsDispatchCommand("toggleTheme")
        XCTAssertTrue(jsNilArg.contains("dispatch(\"toggleTheme\", null)"))
    }

    // MARK: - NotificationScheduler Tests

    func testNotificationSchedulerParseHourMinuteAndSafeNonBundleLifecycle() {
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

        let scheduler = NotificationScheduler()
        XCTAssertFalse(scheduler.isAvailable)
        scheduler.configure()
        scheduler.requestAuthorizationIfNeeded()
        scheduler.syncActiveTimerNotification(
            timerEndMs: Int64(Date().addingTimeInterval(300).timeIntervalSince1970 * 1000),
            mode: 0,
            label: "高数强化",
            minutes: 25
        )
        scheduler.postTimerNotification(id: "t1", title: "专注完成", body: "已记录 25 分钟")
        scheduler.postDailyNotification(id: "d1", title: "每日提醒", body: "看看今天的计划吧")
        scheduler.syncDailySchedule(time: "08:30")
        scheduler.syncDailySchedule(time: "")
    }
}
