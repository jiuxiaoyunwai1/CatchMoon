import Foundation
import WebKit

public final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    public static let scheme = "catchmoon"
    public static let origin = "catchmoon://app"
    public static let entryURL = URL(string: "catchmoon://app/")!

    public let webRoot: URL

    private let lock = NSLock()
    private var stoppedTaskIDs = Set<ObjectIdentifier>()

    public init(webRoot: URL) {
        self.webRoot = webRoot
        super.init()
    }

    public static func mimeType(forPathExtension ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm":
            return "text/html; charset=utf-8"
        case "js", "mjs":
            return "application/javascript; charset=utf-8"
        case "css":
            return "text/css; charset=utf-8"
        case "png":
            return "image/png"
        case "webp":
            return "image/webp"
        case "jpg", "jpeg":
            return "image/jpeg"
        case "svg":
            return "image/svg+xml"
        case "json":
            return "application/json; charset=utf-8"
        case "ico":
            return "image/x-icon"
        case "ics":
            return "text/calendar; charset=utf-8"
        case "woff2":
            return "font/woff2"
        case "txt":
            return "text/plain; charset=utf-8"
        default:
            return "application/octet-stream"
        }
    }

    public func resolveFileURL(for requestURL: URL) -> URL? {
        if let components = URLComponents(url: requestURL, resolvingAgainstBaseURL: false) {
            let encodedPath = components.percentEncodedPath
            let decodedPath = encodedPath.removingPercentEncoding ?? encodedPath
            let decodedSegments = decodedPath.split { $0 == "/" || $0 == "\\" }
            if decodedSegments.contains("..") {
                return nil
            }
        }

        let rawPath = requestURL.path
        if rawPath.contains("\\") {
            return nil
        }

        let pathSegments = rawPath.split(separator: "/")
        if pathSegments.contains("..") {
            return nil
        }

        let trimmed = rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let relativePath = trimmed.isEmpty ? "index.html" : trimmed

        let resolvedRoot = webRoot.standardizedFileURL.resolvingSymlinksInPath().path
        let rootPrefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"

        let candidateURL = webRoot
            .appendingPathComponent(relativePath, isDirectory: false)
            .standardizedFileURL
            .resolvingSymlinksInPath()

        let candidatePath = candidateURL.path
        guard candidatePath.hasPrefix(rootPrefix) else {
            return nil
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidatePath, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }

        return candidateURL
    }

    public func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        clearStopped(taskID)

        guard let requestURL = urlSchemeTask.request.url else {
            respondNotFound(for: urlSchemeTask, requestURL: Self.entryURL, taskID: taskID)
            return
        }

        guard let fileURL = resolveFileURL(for: requestURL),
              let data = try? Data(contentsOf: fileURL) else {
            respondNotFound(for: urlSchemeTask, requestURL: requestURL, taskID: taskID)
            return
        }

        let headers: [String: String] = [
            "Content-Type": Self.mimeType(forPathExtension: fileURL.pathExtension),
            "Content-Length": "\(data.count)",
            "Cache-Control": "no-cache",
            "Access-Control-Allow-Origin": "*"
        ]

        guard let response = HTTPURLResponse(
            url: requestURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            respondNotFound(for: urlSchemeTask, requestURL: requestURL, taskID: taskID)
            return
        }

        deliver(response: response, data: data, to: urlSchemeTask, taskID: taskID)
    }

    public func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        lock.lock()
        stoppedTaskIDs.insert(taskID)
        lock.unlock()
    }

    private func respondNotFound(for urlSchemeTask: WKURLSchemeTask, requestURL: URL, taskID: ObjectIdentifier) {
        let body = Data("Not Found".utf8)
        let headers: [String: String] = [
            "Content-Type": "text/plain; charset=utf-8",
            "Content-Length": "\(body.count)",
            "Cache-Control": "no-cache",
            "Access-Control-Allow-Origin": "*"
        ]
        guard let response = HTTPURLResponse(
            url: requestURL,
            statusCode: 404,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            clearStopped(taskID)
            return
        }
        deliver(response: response, data: body, to: urlSchemeTask, taskID: taskID)
    }

    private func deliver(
        response: HTTPURLResponse,
        data: Data,
        to urlSchemeTask: WKURLSchemeTask,
        taskID: ObjectIdentifier
    ) {
        guard !isStopped(taskID) else {
            clearStopped(taskID)
            return
        }
        urlSchemeTask.didReceive(response)

        guard !isStopped(taskID) else {
            clearStopped(taskID)
            return
        }
        urlSchemeTask.didReceive(data)

        guard !isStopped(taskID) else {
            clearStopped(taskID)
            return
        }
        urlSchemeTask.didFinish()
        clearStopped(taskID)
    }

    private func isStopped(_ taskID: ObjectIdentifier) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stoppedTaskIDs.contains(taskID)
    }

    private func clearStopped(_ taskID: ObjectIdentifier) {
        lock.lock()
        stoppedTaskIDs.remove(taskID)
        lock.unlock()
    }
}
