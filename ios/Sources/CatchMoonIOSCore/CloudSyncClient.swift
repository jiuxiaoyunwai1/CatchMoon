import Darwin
import Foundation
import Security

// MARK: - Configuration

public struct CloudSyncConfig: Codable, Equatable, Sendable {
    public var serverURL: String
    public var token: String
    public var lastSyncedAt: Double
    public var lastServerUpdatedMs: Int64

    private enum CodingKeys: String, CodingKey {
        case serverURL
        case token
        case lastSyncedAt
        case lastServerUpdatedMs
    }

    public init(
        serverURL: String = "",
        token: String = "",
        lastSyncedAt: Double = 0,
        lastServerUpdatedMs: Int64 = 0
    ) {
        self.serverURL = serverURL
        self.token = token
        self.lastSyncedAt = lastSyncedAt
        self.lastServerUpdatedMs = lastServerUpdatedMs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.serverURL = try container.decodeIfPresent(String.self, forKey: .serverURL) ?? ""
        self.token = try container.decodeIfPresent(String.self, forKey: .token) ?? ""
        self.lastSyncedAt = try container.decodeIfPresent(Double.self, forKey: .lastSyncedAt) ?? 0
        self.lastServerUpdatedMs = try container.decodeIfPresent(Int64.self, forKey: .lastServerUpdatedMs) ?? 0
    }

    public var normalizedServerURL: String {
        var trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = components.host,
              !host.isEmpty else {
            return ""
        }
        return trimmed
    }

    public var isConnected: Bool {
        !normalizedServerURL.isEmpty && !token.isEmpty
    }
}

// MARK: - Persistent Store

public enum CloudSyncStore {
    public static let fileName = "cloud-sync.json"

    public static func defaultDirectory() -> URL {
        let fm = FileManager.default
        let base: URL
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            base = appSupport.appendingPathComponent("CatchMoon", isDirectory: true)
        } else {
            base = fm.temporaryDirectory.appendingPathComponent("CatchMoon", isDirectory: true)
        }

        if !fm.fileExists(atPath: base.path) {
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        }

        var mutableURL = base
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)

        return base
    }

    public static func fileURL(in directory: URL? = nil) -> URL {
        let targetDir = directory ?? defaultDirectory()
        return targetDir.appendingPathComponent(fileName, isDirectory: false)
    }

    public static func load(from directory: URL? = nil) -> CloudSyncConfig {
        let url = fileURL(in: directory)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(CloudSyncConfig.self, from: data) else {
            return CloudSyncConfig()
        }
        return config
    }

    public static func save(_ config: CloudSyncConfig, to directory: URL? = nil) throws {
        let fm = FileManager.default
        let baseDirectory = directory ?? defaultDirectory()
        if !fm.fileExists(atPath: baseDirectory.path) {
            try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)

        let targetURL = baseDirectory.appendingPathComponent(fileName, isDirectory: false)
        let tempURL = baseDirectory.appendingPathComponent(
            ".\(fileName).\(UUID().uuidString).tmp",
            isDirectory: false
        )

        let fd = tempURL.path.withCString { pathPtr in
            Darwin.open(pathPtr, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        }
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        var fdOpen = true
        var moved = false
        defer {
            if fdOpen {
                _ = Darwin.close(fd)
            }
            if !moved {
                _ = tempURL.path.withCString { Darwin.unlink($0) }
            }
        }

        if Darwin.fchmod(fd, mode_t(0o600)) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var written = 0
            while written < rawBuffer.count {
                let n = Darwin.write(fd, base.advanced(by: written), rawBuffer.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    let err = errno
                    throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EIO)
                }
                written += n
            }
        }

        _ = Darwin.fsync(fd)
        fdOpen = false
        if Darwin.close(fd) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        let renameResult = tempURL.path.withCString { src in
            targetURL.path.withCString { dst in
                Darwin.rename(src, dst)
            }
        }
        if renameResult != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        moved = true

        var excludedTarget = targetURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excludedTarget.setResourceValues(values)
    }
}

// MARK: - Mobile Custom URL Scheme Auth Protocol

public enum MobileAuthProtocol {
    public static let callbackScheme = "catchmoon-auth"

    public static func generateState() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            for idx in bytes.indices {
                bytes[idx] = UInt8.random(in: 0...255, using: &rng)
            }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func buildMobileLoginURL(serverURL: String, state: String) -> URL? {
        let normalized = CloudSyncConfig(serverURL: serverURL).normalizedServerURL
        guard !normalized.isEmpty, !state.isEmpty else {
            return nil
        }
        guard var components = URLComponents(string: "\(normalized)/api/auth/desktop-login") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "scheme", value: callbackScheme),
            URLQueryItem(name: "state", value: state)
        ]
        return components.url
    }

    public static func parseCallbackURL(_ url: URL, expectedState: String) -> String? {
        guard !expectedState.isEmpty else { return nil }
        guard url.scheme?.lowercased() == callbackScheme,
              url.host?.lowercased() == "callback",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        guard let state = queryItems.first(where: { $0.name == "state" })?.value,
              constantTimeEquals(state, expectedState) else {
            return nil
        }

        guard let token = queryItems.first(where: { $0.name == "token" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            return nil
        }
        return token
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        guard lhsBytes.count == rhsBytes.count else {
            return false
        }
        var diff: UInt8 = 0
        for index in lhsBytes.indices {
            diff |= lhsBytes[index] ^ rhsBytes[index]
        }
        return diff == 0
    }
}

// MARK: - Cloud Sync Client

public enum CloudSyncResult: Equatable, Sendable {
    case updated(String, Int64)
    case noRemoteData
    case unauthorized
    case failed(String)
}

public enum CloudSyncError: Error, LocalizedError, Equatable, Sendable {
    case notConfigured
    case invalidURL
    case unauthorized
    case httpError(Int)
    case invalidPayload
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未连接云端同步"
        case .invalidURL:
            return "同步服务器地址无效"
        case .unauthorized:
            return "登录凭证已失效，请重新验证"
        case .httpError(let code):
            return "服务器返回 HTTP \(code)"
        case .invalidPayload:
            return "本地学习数据编码失败"
        case .networkError(let detail):
            return detail
        }
    }
}

public enum CloudSyncClient {
    private struct PushResponseBody: Decodable {
        let updatedMs: Int64?
    }

    public static func shouldApplyRemote(
        serverUpdatedMs: Int64,
        lastServerUpdatedMs: Int64,
        force: Bool
    ) -> Bool {
        if force || serverUpdatedMs <= 0 {
            return true
        }
        return serverUpdatedMs > lastServerUpdatedMs
    }

    public static func pull(
        config: CloudSyncConfig,
        session: URLSession = .shared
    ) async -> CloudSyncResult {
        guard config.isConnected else {
            return .failed("尚未配置云端同步")
        }
        guard let url = URL(string: "\(config.normalizedServerURL)/api/sync") else {
            return .failed("同步服务器地址无效")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failed("服务器响应无效")
            }

            switch http.statusCode {
            case 204:
                return .noRemoteData
            case 401:
                return .unauthorized
            case 200:
                guard let raw = String(data: data, encoding: .utf8) else {
                    return .failed("云端数据解码失败")
                }
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    return .noRemoteData
                }
                let serverUpdatedMs = http.value(forHTTPHeaderField: "X-Sync-Updated-Ms")
                    .flatMap { Int64($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
                return .updated(raw, serverUpdatedMs)
            default:
                return .failed("HTTP \(http.statusCode)")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public static func push(
        config: CloudSyncConfig,
        rawJSON: String,
        session: URLSession = .shared
    ) async -> Result<Int64, Error> {
        guard config.isConnected else {
            return .failure(CloudSyncError.notConfigured)
        }
        guard let url = URL(string: "\(config.normalizedServerURL)/api/sync") else {
            return .failure(CloudSyncError.invalidURL)
        }
        guard let body = rawJSON.data(using: .utf8) else {
            return .failure(CloudSyncError.invalidPayload)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(CloudSyncError.networkError("服务器响应无效"))
            }

            switch http.statusCode {
            case 200...299:
                let updatedMs = (try? JSONDecoder().decode(PushResponseBody.self, from: data))?.updatedMs ?? 0
                return .success(updatedMs)
            case 401:
                return .failure(CloudSyncError.unauthorized)
            default:
                return .failure(CloudSyncError.httpError(http.statusCode))
            }
        } catch {
            return .failure(CloudSyncError.networkError(error.localizedDescription))
        }
    }
}
