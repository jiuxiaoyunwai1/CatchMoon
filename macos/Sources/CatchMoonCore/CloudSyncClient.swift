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

    public static func fileURL(in baseDirectory: URL) -> URL {
        baseDirectory.appendingPathComponent(fileName, isDirectory: false)
    }

    public static func load(from baseDirectory: URL) -> CloudSyncConfig {
        let url = fileURL(in: baseDirectory)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(CloudSyncConfig.self, from: data) else {
            return CloudSyncConfig()
        }
        return config
    }

    public static func save(_ config: CloudSyncConfig, to baseDirectory: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: baseDirectory.path) {
            try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)

        let targetURL = fileURL(in: baseDirectory)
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
    }
}

// MARK: - Loopback Passkey Auth Server

public final class LoopbackAuthServer: @unchecked Sendable {
    public enum AuthError: Error, LocalizedError, Equatable, Sendable {
        case socketError(String)
        case timedOut
        case cancelled

        public var errorDescription: String? {
            switch self {
            case .socketError(let detail):
                return "本地回调服务异常：\(detail)"
            case .timedOut:
                return "浏览器验证超时，请重新发起登录"
            case .cancelled:
                return "已取消浏览器验证"
            }
        }
    }

    public let expectedState: String
    public private(set) var port: UInt16 = 0

    private let lock = NSLock()
    private var isStopped = false
    private var completion: (@Sendable (Result<String, Error>) -> Void)?
    private let queue = DispatchQueue(label: "com.catchmoon.loopback-auth", qos: .userInitiated)

    public init(expectedState: String = LoopbackAuthServer.generateState()) {
        self.expectedState = expectedState
    }

    deinit {
        stop(notifyCancelled: false)
    }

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

    public static func buildDesktopLoginURL(serverURL: String, port: UInt16, state: String) -> URL? {
        let normalized = CloudSyncConfig(serverURL: serverURL).normalizedServerURL
        guard !normalized.isEmpty, port > 0, !state.isEmpty else {
            return nil
        }
        guard var components = URLComponents(string: "\(normalized)/api/auth/desktop-login") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "port", value: String(port)),
            URLQueryItem(name: "state", value: state)
        ]
        return components.url
    }

    public static func parseCallbackRequest(_ rawHTTP: String, expectedState: String) -> String? {
        guard !expectedState.isEmpty else { return nil }
        guard let firstLine = rawHTTP.components(separatedBy: "\r\n").first
            ?? rawHTTP.components(separatedBy: "\n").first else {
            return nil
        }
        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0] == "GET" else {
            return nil
        }

        let target = String(parts[1])
        let components: URLComponents?
        if target.hasPrefix("http://") || target.hasPrefix("https://") {
            components = URLComponents(string: target)
        } else if target.hasPrefix("/") {
            components = URLComponents(string: "http://127.0.0.1\(target)")
        } else {
            return nil
        }

        guard let parsed = components, parsed.path == "/callback" else {
            return nil
        }

        let queryItems = parsed.queryItems ?? []
        let state = queryItems.first(where: { $0.name == "state" })?.value
        let token = queryItems.first(where: { $0.name == "token" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard state == expectedState, let validToken = token, !validToken.isEmpty else {
            return nil
        }
        return validToken
    }

    @discardableResult
    public func start(
        timeoutSeconds: TimeInterval = 120,
        onResult: @escaping @Sendable (Result<String, Error>) -> Void
    ) throws -> UInt16 {
        let listenFD = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard listenFD >= 0 else {
            throw AuthError.socketError("无法创建本地监听套接字 (\(errno))")
        }

        var reuseAddr: Int32 = 1
        _ = Darwin.setsockopt(
            listenFD,
            SOL_SOCKET,
            SO_REUSEADDR,
            &reuseAddr,
            socklen_t(MemoryLayout<Int32>.size)
        )
        var noSigPipe: Int32 = 1
        _ = Darwin.setsockopt(
            listenFD,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &noSigPipe,
            socklen_t(MemoryLayout<Int32>.size)
        )

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(0).bigEndian
        addr.sin_addr = in_addr(s_addr: Darwin.inet_addr("127.0.0.1"))

        let bindStatus = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(listenFD, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindStatus == 0 else {
            let err = errno
            Darwin.close(listenFD)
            throw AuthError.socketError("无法绑定 127.0.0.1 (\(err))")
        }

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameStatus = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(listenFD, sockPtr, &addrLen)
            }
        }
        guard nameStatus == 0 else {
            let err = errno
            Darwin.close(listenFD)
            throw AuthError.socketError("无法读取本地端口 (\(err))")
        }

        guard Darwin.listen(listenFD, 8) == 0 else {
            let err = errno
            Darwin.close(listenFD)
            throw AuthError.socketError("无法监听回调端口 (\(err))")
        }

        let assignedPort = UInt16(bigEndian: boundAddr.sin_port)
        lock.lock()
        self.port = assignedPort
        self.isStopped = false
        self.completion = onResult
        lock.unlock()

        let deadline = Date().addingTimeInterval(max(1, timeoutSeconds))
        let state = expectedState

        queue.async { [weak self] in
            defer {
                Darwin.close(listenFD)
            }

            while true {
                guard let self, !self.checkStopped() else {
                    return
                }

                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 {
                    self.deliver(.failure(AuthError.timedOut))
                    return
                }

                let sliceMs = Int32(min(200.0, max(10.0, remaining * 1000.0)))
                var pfd = pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0)
                let ready = Darwin.poll(&pfd, 1, sliceMs)
                if ready < 0 {
                    if errno == EINTR { continue }
                    self.deliver(.failure(AuthError.socketError("监听轮询异常 (\(errno))")))
                    return
                }
                if ready == 0 {
                    continue
                }
                if (pfd.revents & Int16(POLLIN)) == 0 {
                    continue
                }

                var clientAddr = sockaddr_in()
                var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                        Darwin.accept(listenFD, sockPtr, &clientLen)
                    }
                }
                if clientFD < 0 {
                    continue
                }

                let token = Self.handleClientConnection(clientFD: clientFD, expectedState: state)
                if let token {
                    self.deliver(.success(token))
                    return
                }
            }
        }

        return assignedPort
    }

    public func stop(notifyCancelled: Bool = false) {
        lock.lock()
        isStopped = true
        let handler = completion
        completion = nil
        lock.unlock()

        if notifyCancelled, let handler {
            DispatchQueue.main.async {
                handler(.failure(AuthError.cancelled))
            }
        }
    }

    private func checkStopped() -> Bool {
        lock.lock()
        let stopped = isStopped
        lock.unlock()
        return stopped
    }

    private func deliver(_ result: Result<String, Error>) {
        lock.lock()
        isStopped = true
        let handler = completion
        completion = nil
        lock.unlock()

        guard let handler else { return }
        DispatchQueue.main.async {
            handler(result)
        }
    }

    private static func handleClientConnection(clientFD: Int32, expectedState: String) -> String? {
        defer {
            Darwin.close(clientFD)
        }

        var noSigPipe: Int32 = 1
        _ = Darwin.setsockopt(
            clientFD,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &noSigPipe,
            socklen_t(MemoryLayout<Int32>.size)
        )
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        _ = Darwin.setsockopt(
            clientFD,
            SOL_SOCKET,
            SO_RCVTIMEO,
            &timeout,
            socklen_t(MemoryLayout<timeval>.size)
        )
        _ = Darwin.setsockopt(
            clientFD,
            SOL_SOCKET,
            SO_SNDTIMEO,
            &timeout,
            socklen_t(MemoryLayout<timeval>.size)
        )

        var requestData = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let headerTerminator = Data([0x0D, 0x0A, 0x0D, 0x0A])

        while requestData.count < 16_384 {
            let n = Darwin.recv(clientFD, &buffer, buffer.count, 0)
            if n > 0 {
                requestData.append(buffer, count: n)
                if requestData.range(of: headerTerminator) != nil {
                    break
                }
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }

        guard !requestData.isEmpty,
              let rawHTTP = String(data: requestData, encoding: .utf8) else {
            return nil
        }

        let firstLine = rawHTTP.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        let pathTarget = parts.count >= 2 ? String(parts[1]) : ""

        if !pathTarget.hasPrefix("/callback") {
            sendHTTPResponse(
                clientFD: clientFD,
                statusLine: "HTTP/1.1 404 Not Found",
                contentType: "text/plain; charset=utf-8",
                body: "Not Found"
            )
            return nil
        }

        if let token = parseCallbackRequest(rawHTTP, expectedState: expectedState) {
            sendHTTPResponse(
                clientFD: clientFD,
                statusLine: "HTTP/1.1 200 OK",
                contentType: "text/html; charset=utf-8",
                body: successHTMLPage
            )
            return token
        } else {
            sendHTTPResponse(
                clientFD: clientFD,
                statusLine: "HTTP/1.1 400 Bad Request",
                contentType: "text/html; charset=utf-8",
                body: invalidHTMLPage
            )
            return nil
        }
    }

    private static func sendHTTPResponse(
        clientFD: Int32,
        statusLine: String,
        contentType: String,
        body: String
    ) {
        let bodyData = Data(body.utf8)
        let headers = [
            statusLine,
            "Content-Type: \(contentType)",
            "Content-Length: \(bodyData.count)",
            "Cache-Control: no-store",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")

        var payload = Data(headers.utf8)
        payload.append(bodyData)

        payload.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var sent = 0
            while sent < rawBuffer.count {
                let n = Darwin.send(clientFD, base.advanced(by: sent), rawBuffer.count - sent, 0)
                if n < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if n == 0 { break }
                sent += n
            }
        }
    }

    private static let successHTMLPage = """
    <!doctype html>
    <html lang="zh-CN">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <title>登录成功 - CatchMoon的自习室</title>
      <style>
        body {
          margin: 0;
          min-height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          background: #fbf7f1;
          color: #493332;
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Hiragino Sans GB", sans-serif;
        }
        .card {
          max-width: 420px;
          margin: 24px;
          padding: 32px 28px;
          border-radius: 20px;
          background: #fffdfa;
          border: 1px solid #eee2d9;
          box-shadow: 0 12px 32px rgba(73, 51, 50, 0.08);
          text-align: center;
        }
        .badge {
          display: inline-flex;
          align-items: center;
          justify-content: center;
          width: 48px;
          height: 48px;
          border-radius: 999px;
          background: #f9e5df;
          color: #a04e54;
          font-size: 24px;
          margin-bottom: 16px;
        }
        h1 {
          margin: 0 0 10px;
          font-size: 20px;
          font-weight: 600;
        }
        p {
          margin: 0;
          font-size: 14px;
          line-height: 1.6;
          color: #785f5b;
        }
      </style>
    </head>
    <body>
      <div class="card">
        <div class="badge">✓</div>
        <h1>登录成功</h1>
        <p>登录成功，可以关闭此标签页并返回 CatchMoon的自习室</p>
      </div>
    </body>
    </html>
    """

    private static let invalidHTMLPage = """
    <!doctype html>
    <html lang="zh-CN">
    <head>
      <meta charset="utf-8" />
      <title>验证失败 - CatchMoon的自习室</title>
      <style>
        body {
          margin: 0;
          min-height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          background: #fbf7f1;
          color: #493332;
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
        }
        .card {
          max-width: 400px;
          padding: 28px;
          border-radius: 18px;
          background: #fffdfa;
          border: 1px solid #eee2d9;
          text-align: center;
        }
        p { color: #785f5b; font-size: 14px; }
      </style>
    </head>
    <body>
      <div class="card">
        <h2>验证参数无效</h2>
        <p>请返回 CatchMoon的自习室 重新发起验证。</p>
      </div>
    </body>
    </html>
    """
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

public final class CloudSyncClient {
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
