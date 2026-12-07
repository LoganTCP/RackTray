import Foundation

public enum ProxmoxError: LocalizedError, Sendable {
    case invalidHostURL(String)
    case missingCredentials
    case unauthorized
    case httpError(statusCode: Int, body: String)
    case noNodesFound
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidHostURL(let raw):
            return "Invalid Proxmox host URL: \(raw)"
        case .missingCredentials:
            return "Proxmox host URL, Token ID, and Token Secret are required."
        case .unauthorized:
            return "Proxmox rejected the API token (HTTP 401/403). Check Token ID, Secret, and privileges."
        case .httpError(let statusCode, let body):
            let snippet = body.prefix(120)
            return "Proxmox API error (HTTP \(statusCode))\(snippet.isEmpty ? "" : ": \(snippet)")"
        case .noNodesFound:
            return "No Proxmox nodes were returned by /api2/json/nodes."
        case .decodingFailed(let detail):
            return "Failed to parse Proxmox response: \(detail)"
        }
    }
}

public struct ProxmoxConnectionConfig: Sendable, Equatable {
    public let hostURL: String
    public let nodeName: String
    public let tokenID: String
    public let tokenSecret: String
    public let allowSelfSignedCerts: Bool

    public init(
        hostURL: String,
        nodeName: String = "",
        tokenID: String,
        tokenSecret: String,
        allowSelfSignedCerts: Bool = true
    ) {
        self.hostURL = hostURL
        self.nodeName = nodeName
        self.tokenID = tokenID
        self.tokenSecret = tokenSecret
        self.allowSelfSignedCerts = allowSelfSignedCerts
    }
}

public struct ProxmoxConnectionTestResult: Sendable, Equatable {
    public let nodeName: String
    public let latencyMs: Int
    public let containerCount: Int
    public let zfsPoolCount: Int
    public let pveVersion: String?
}

public actor ProxmoxService {
    private let decoder = JSONDecoder()

    public init() {}

    /// Fetches full node status, LXC containers, and ZFS pool health/resilver state.
    public func fetchSnapshot(config: ProxmoxConnectionConfig) async throws -> ProxmoxSnapshot {
        let baseURL = try Self.normalizeBaseURL(config.hostURL)
        let authHeader = try Self.buildAuthorizationHeader(
            tokenID: config.tokenID,
            tokenSecret: config.tokenSecret
        )

        let session = Self.makeSession(host: baseURL.host, allowSelfSigned: config.allowSelfSignedCerts)
        defer { session.finishTasksAndInvalidate() }

        // Always query /api2/json/nodes to populate multi-node cluster switcher (and auto-discover if nodeName is blank)
        let nodesList: [ProxmoxNodeSummary]
        if let nodesEnvelope: ProxmoxEnvelope<[ProxmoxNodeSummary]> = try? await request(
            session: session,
            baseURL: baseURL,
            path: "/api2/json/nodes",
            authHeader: authHeader
        ) {
            nodesList = nodesEnvelope.data.sorted {
                $0.node.localizedCaseInsensitiveCompare($1.node) == .orderedAscending
            }
        } else {
            nodesList = []
        }

        let targetNode: String
        let trimmedNode = config.nodeName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedNode.isEmpty {
            guard let preferred = nodesList.first(where: { $0.status?.lowercased() == "online" })
                    ?? nodesList.first else {
                // Re-run unswallowed to surface auth/network error accurately
                let nodesEnvelope: ProxmoxEnvelope<[ProxmoxNodeSummary]> = try await request(
                    session: session,
                    baseURL: baseURL,
                    path: "/api2/json/nodes",
                    authHeader: authHeader
                )
                guard let fallback = nodesEnvelope.data.first else {
                    throw ProxmoxError.noNodesFound
                }
                targetNode = fallback.node
                return try await fetchNodeSnapshot(
                    session: session,
                    baseURL: baseURL,
                    authHeader: authHeader,
                    targetNode: targetNode,
                    availableNodes: nodesEnvelope.data
                )
            }
            targetNode = preferred.node
        } else {
            targetNode = trimmedNode
        }

        return try await fetchNodeSnapshot(
            session: session,
            baseURL: baseURL,
            authHeader: authHeader,
            targetNode: targetNode,
            availableNodes: nodesList
        )
    }

    private func fetchNodeSnapshot(
        session: URLSession,
        baseURL: URL,
        authHeader: String,
        targetNode: String,
        availableNodes: [ProxmoxNodeSummary]
    ) async throws -> ProxmoxSnapshot {
        let encodedNode = targetNode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? targetNode

        async let statusEnvelope: ProxmoxEnvelope<ProxmoxNodeStatusPayload> = request(
            session: session,
            baseURL: baseURL,
            path: "/api2/json/nodes/\(encodedNode)/status",
            authHeader: authHeader
        )
        async let lxcEnvelope: ProxmoxEnvelope<[LXCContainer]> = request(
            session: session,
            baseURL: baseURL,
            path: "/api2/json/nodes/\(encodedNode)/lxc",
            authHeader: authHeader
        )
        async let zfsPoolsTask: [ZFSPoolStatus] = fetchZFSPools(
            session: session,
            baseURL: baseURL,
            encodedNode: encodedNode,
            authHeader: authHeader
        )

        let status = try await statusEnvelope.data
        let containers = (try? await lxcEnvelope.data) ?? []
        let zfsPools = await zfsPoolsTask

        let sortedContainers = containers.sorted { lhs, rhs in
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }

        let resolvedNodes = availableNodes.isEmpty
            ? [ProxmoxNodeSummary(node: targetNode, status: "online")]
            : availableNodes

        return ProxmoxSnapshot(
            nodeName: targetNode,
            availableNodes: resolvedNodes,
            cpuPercent: status.cpuPercent,
            cpuCores: status.cpuinfo?.cpus ?? status.cpuinfo?.cores ?? 0,
            cpuModel: status.cpuinfo?.model,
            memoryUsedBytes: status.memory.used,
            memoryTotalBytes: status.memory.total,
            uptimeSeconds: status.uptime ?? 0,
            loadAverage: status.loadavg ?? [],
            pveVersion: status.pveversion,
            containers: sortedContainers,
            zfsPools: zfsPools,
            fetchedAt: Date()
        )
    }

    /// Executes an opt-in LXC container power action (requires `VM.PowerMgmt` on the API token).
    public func performLXCAction(
        _ action: LXCPowerAction,
        vmid: Int,
        nodeName: String,
        config: ProxmoxConnectionConfig
    ) async throws -> String {
        let baseURL = try Self.normalizeBaseURL(config.hostURL)
        let authHeader = try Self.buildAuthorizationHeader(
            tokenID: config.tokenID,
            tokenSecret: config.tokenSecret
        )
        let session = Self.makeSession(host: baseURL.host, allowSelfSigned: config.allowSelfSignedCerts)
        defer { session.finishTasksAndInvalidate() }

        let encodedNode = nodeName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nodeName
        let path = Self.lxcPowerActionPath(node: encodedNode, vmid: vmid, action: action)
        let envelope: ProxmoxEnvelope<String?> = try await postRequest(
            session: session,
            baseURL: baseURL,
            path: path,
            authHeader: authHeader,
            formBody: nil
        )
        return envelope.data ?? "OK"
    }

    /// Executes an opt-in Proxmox node power action (requires `Sys.PowerMgmt` on the API token).
    public func performNodeAction(
        _ action: NodePowerAction,
        nodeName: String,
        config: ProxmoxConnectionConfig
    ) async throws -> String {
        let baseURL = try Self.normalizeBaseURL(config.hostURL)
        let authHeader = try Self.buildAuthorizationHeader(
            tokenID: config.tokenID,
            tokenSecret: config.tokenSecret
        )
        let session = Self.makeSession(host: baseURL.host, allowSelfSigned: config.allowSelfSignedCerts)
        defer { session.finishTasksAndInvalidate() }

        let encodedNode = nodeName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nodeName
        let path = "/api2/json/nodes/\(encodedNode)/status"
        let body = Self.nodePowerActionBody(action: action)
        let envelope: ProxmoxEnvelope<String?> = try await postRequest(
            session: session,
            baseURL: baseURL,
            path: path,
            authHeader: authHeader,
            formBody: body
        )
        return envelope.data ?? "OK"
    }

    public static func lxcPowerActionPath(node: String, vmid: Int, action: LXCPowerAction) -> String {
        "/api2/json/nodes/\(node)/lxc/\(vmid)/status/\(action.rawValue)"
    }

    public static func nodePowerActionBody(action: NodePowerAction) -> String {
        "command=\(action.rawValue)"
    }

    public func testConnection(config: ProxmoxConnectionConfig) async throws -> ProxmoxConnectionTestResult {
        let start = ContinuousClock.now
        let snapshot = try await fetchSnapshot(config: config)
        let elapsed = start.duration(to: .now)
        let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        return ProxmoxConnectionTestResult(
            nodeName: snapshot.nodeName,
            latencyMs: max(ms, 1),
            containerCount: snapshot.containers.count,
            zfsPoolCount: snapshot.zfsPools.count,
            pveVersion: snapshot.pveVersion
        )
    }

    // MARK: - ZFS Fetching & Parsing

    private func fetchZFSPools(
        session: URLSession,
        baseURL: URL,
        encodedNode: String,
        authHeader: String
    ) async -> [ZFSPoolStatus] {
        guard let listEnvelope: ProxmoxEnvelope<[ZFSPoolSummary]> = try? await request(
            session: session,
            baseURL: baseURL,
            path: "/api2/json/nodes/\(encodedNode)/disks/zfs",
            authHeader: authHeader
        ) else {
            return []
        }

        let summaries = listEnvelope.data
        if summaries.isEmpty { return [] }

        return await withTaskGroup(of: (Int, ZFSPoolStatus).self) { group in
            for (index, summary) in summaries.enumerated() {
                group.addTask {
                    let encodedPool = summary.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? summary.name
                    let detailEnvelope: ProxmoxEnvelope<ZFSPoolDetailPayload>? = try? await self.request(
                        session: session,
                        baseURL: baseURL,
                        path: "/api2/json/nodes/\(encodedNode)/disks/zfs/\(encodedPool)",
                        authHeader: authHeader
                    )
                    let status = Self.combineZFSPool(summary: summary, detail: detailEnvelope?.data)
                    return (index, status)
                }
            }

            var ordered: [(Int, ZFSPoolStatus)] = []
            for await item in group {
                ordered.append(item)
            }
            return ordered.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    public static func combineZFSPool(
        summary: ZFSPoolSummary,
        detail: ZFSPoolDetailPayload?
    ) -> ZFSPoolStatus {
        let rawHealth = detail?.state ?? summary.health
        let health = ZFSHealthState(rawHealth: rawHealth)
        let scan = detail?.scan?.trimmingCharacters(in: .whitespacesAndNewlines)
        let scanLower = scan?.lowercased() ?? ""

        let isResilvering = scanLower.contains("resilver in progress") ||
            (scanLower.contains("resilver") && scanLower.contains("done") && !scanLower.contains("resilvered"))
        let isScrubbing = scanLower.contains("scrub in progress")

        let progressPercent = extractPercentage(from: scan)

        var readErr = 0
        var writeErr = 0
        var cksumErr = 0
        if let children = detail?.children {
            accumulateErrors(children, read: &readErr, write: &writeErr, cksum: &cksumErr)
        }

        let errorsText = detail?.errors?.trimmingCharacters(in: .whitespacesAndNewlines)
        let meaningfulError = (errorsText?.lowercased().contains("no known data errors") == true) ? nil : errorsText

        return ZFSPoolStatus(
            name: summary.name,
            health: health,
            sizeBytes: summary.size ?? 0,
            allocBytes: summary.alloc ?? 0,
            freeBytes: summary.free ?? 0,
            fragmentationPercent: summary.frag,
            scanSummary: scan?.isEmpty == true ? nil : scan,
            isResilvering: isResilvering,
            isScrubbing: isScrubbing,
            resilverProgressPercent: (isResilvering || isScrubbing) ? progressPercent : nil,
            errorSummary: meaningfulError,
            readErrors: readErr,
            writeErrors: writeErr,
            checksumErrors: cksumErr
        )
    }

    private static func accumulateErrors(
        _ nodes: [ZFSPoolDetailPayload.VDevChild],
        read: inout Int,
        write: inout Int,
        cksum: inout Int
    ) {
        for node in nodes {
            if let children = node.children, !children.isEmpty {
                // Leaf vdevs roll up into parent vdevs in zpool status, so only sum leaves to avoid double counting.
                accumulateErrors(children, read: &read, write: &write, cksum: &cksum)
            } else {
                read += node.read ?? 0
                write += node.write ?? 0
                cksum += node.cksum ?? 0
            }
        }
    }

    public static func extractPercentage(from text: String?) -> Double? {
        guard let text else { return nil }
        let pattern = #"(\d+(?:\.\d+)?)\s*%"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let value = Double(text[range]) else {
            return nil
        }
        return min(max(value, 0.0), 100.0)
    }

    // MARK: - HTTP Helpers

    private func request<T: Decodable & Sendable>(
        session: URLSession,
        baseURL: URL,
        path: String,
        authHeader: String
    ) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw ProxmoxError.invalidHostURL(baseURL.absoluteString + path)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.timeoutInterval = 12
        urlRequest.setValue(authHeader, forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw ProxmoxError.httpError(statusCode: -1, body: "Non-HTTP response")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw ProxmoxError.unauthorized
        }

        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ProxmoxError.httpError(statusCode: http.statusCode, body: body)
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw ProxmoxError.decodingFailed(error.localizedDescription)
        }
    }

    private func postRequest<T: Decodable & Sendable>(
        session: URLSession,
        baseURL: URL,
        path: String,
        authHeader: String,
        formBody: String?
    ) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw ProxmoxError.invalidHostURL(baseURL.absoluteString + path)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 15
        urlRequest.setValue(authHeader, forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let formBody, let bodyData = formBody.data(using: .utf8) {
            urlRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = bodyData
        }

        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw ProxmoxError.httpError(statusCode: -1, body: "Non-HTTP response")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw ProxmoxError.unauthorized
        }

        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ProxmoxError.httpError(statusCode: http.statusCode, body: body)
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw ProxmoxError.decodingFailed(error.localizedDescription)
        }
    }

    public static func normalizeBaseURL(_ raw: String) throws -> URL {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ProxmoxError.missingCredentials
        }
        if !trimmed.contains("://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let url = URL(string: trimmed), url.host != nil else {
            throw ProxmoxError.invalidHostURL(raw)
        }
        return url
    }

    public static func buildAuthorizationHeader(tokenID: String, tokenSecret: String) throws -> String {
        var cleanID = tokenID.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSecret = tokenSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleanID.hasPrefix("PVEAPIToken=") {
            cleanID = String(cleanID.dropFirst("PVEAPIToken=".count))
        }

        // Allow users who pasted "user@pam!token=secret" into tokenID when secret is blank
        if cleanSecret.isEmpty && cleanID.contains("=") {
            return "PVEAPIToken=\(cleanID)"
        }

        guard !cleanID.isEmpty, !cleanSecret.isEmpty else {
            throw ProxmoxError.missingCredentials
        }

        return "PVEAPIToken=\(cleanID)=\(cleanSecret)"
    }

    private static func makeSession(host: String?, allowSelfSigned: Bool) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        let delegate = SelfSignedTLSDelegate(allowedHost: host, allowSelfSigned: allowSelfSigned)
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }
}
