import Foundation

/// Fetches and caches website favicons for Additional Shortcuts (supports both public domains and LAN/homelab servers).
public actor FaviconService {
    private var memoryCache: [String: Data] = [:]
    private let cacheDirectory: URL

    public init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = caches
            .appendingPathComponent("RackTray", isDirectory: true)
            .appendingPathComponent("favicons", isDirectory: true)
    }

    public func fetchFaviconData(for pageURL: URL, forceRefresh: Bool = false) async -> Data? {
        guard let host = pageURL.host, !host.isEmpty else { return nil }
        let key = cacheKey(for: pageURL)

        if !forceRefresh {
            if let cached = memoryCache[key] {
                return cached
            }
            let fileURL = cacheDirectory.appendingPathComponent("\(key).img")
            if let diskData = try? Data(contentsOf: fileURL), !diskData.isEmpty {
                memoryCache[key] = diskData
                return diskData
            }
        }

        let scheme = (pageURL.scheme?.lowercased() == "http") ? "http" : "https"
        let portSegment = pageURL.port.map { ":\($0)" } ?? ""
        let formattedHost = (host.contains(":") && !(host.hasPrefix("[") && host.hasSuffix("]"))) ? "[\(host)]" : host
        let origin = "\(scheme)://\(formattedHost)\(portSegment)"

        var candidates: [URL] = []
        if let touch = URL(string: "\(origin)/apple-touch-icon.png") {
            candidates.append(touch)
        }
        if let ico = URL(string: "\(origin)/favicon.ico") {
            candidates.append(ico)
        }
        if let png = URL(string: "\(origin)/favicon.png") {
            candidates.append(png)
        }
        if Self.isLikelyPublicDomain(host),
           let encodedHost = host.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let google = URL(string: "https://www.google.com/s2/favicons?sz=64&domain=\(encodedHost)") {
            candidates.append(google)
        }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.timeoutIntervalForRequest = 6
        sessionConfig.timeoutIntervalForResource = 10
        let delegate = SelfSignedTLSDelegate(allowedHost: host, allowSelfSigned: true)
        let session = URLSession(configuration: sessionConfig, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        for url in candidates {
            var req = URLRequest(url: url)
            req.timeoutInterval = 6
            req.setValue("RackTray/1.4", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  Self.looksLikeImageData(data, contentType: http.value(forHTTPHeaderField: "Content-Type")) else {
                continue
            }

            memoryCache[key] = data
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let fileURL = cacheDirectory.appendingPathComponent("\(key).img")
            try? data.write(to: fileURL, options: .atomic)
            return data
        }

        return nil
    }

    private func cacheKey(for url: URL) -> String {
        let host = url.host ?? "unknown"
        let port = url.port.map(String.init) ?? ""
        let raw = port.isEmpty ? host : "\(host)_\(port)"
        return raw.replacingOccurrences(of: #"[^A-Za-z0-9._-]"#, with: "_", options: .regularExpression)
    }

    private static func isLikelyPublicDomain(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower.hasSuffix(".local") || lower.hasSuffix(".lan") || lower.hasSuffix(".home") {
            return false
        }
        if lower.contains(":") { return false } // IPv6
        let parts = lower.split(separator: ".")
        if parts.count == 4 && parts.allSatisfy({ Int($0) != nil }) {
            return false // IPv4
        }
        return parts.count >= 2
    }

    private static func looksLikeImageData(_ data: Data, contentType: String?) -> Bool {
        guard data.count >= 32, data.count <= 2_000_000 else { return false }
        if let ct = contentType?.lowercased(), ct.contains("text/html") {
            return false
        }
        if let prefix = String(data: data.prefix(64), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           prefix.hasPrefix("<!doctype") || prefix.hasPrefix("<html") {
            return false
        }
        return true
    }
}
