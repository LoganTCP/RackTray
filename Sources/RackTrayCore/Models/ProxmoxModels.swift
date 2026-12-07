import Foundation

// MARK: - Generic Proxmox API Envelope

public struct ProxmoxEnvelope<T: Decodable & Sendable>: Decodable, Sendable {
    public let data: T

    public init(data: T) {
        self.data = data
    }
}

// MARK: - Nodes Discovery

public struct ProxmoxNodeSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { node }
    public let node: String
    public let status: String?
    public let cpu: Double?
    public let maxcpu: Int?
    public let mem: UInt64?
    public let maxmem: UInt64?
    public let uptime: TimeInterval?

    public init(
        node: String,
        status: String? = nil,
        cpu: Double? = nil,
        maxcpu: Int? = nil,
        mem: UInt64? = nil,
        maxmem: UInt64? = nil,
        uptime: TimeInterval? = nil
    ) {
        self.node = node
        self.status = status
        self.cpu = cpu
        self.maxcpu = maxcpu
        self.mem = mem
        self.maxmem = maxmem
        self.uptime = uptime
    }
}

// MARK: - Node Status (/api2/json/nodes/{node}/status)

public struct ProxmoxNodeStatusPayload: Codable, Sendable, Equatable {
    public struct CPUInfo: Codable, Sendable, Equatable {
        public let cpus: Int?
        public let cores: Int?
        public let sockets: Int?
        public let model: String?
    }

    public struct MemoryInfo: Codable, Sendable, Equatable {
        public let used: UInt64
        public let total: UInt64
        public let free: UInt64?
    }

    public let cpu: Double
    public let cpuinfo: CPUInfo?
    public let memory: MemoryInfo
    public let uptime: TimeInterval?
    public let loadavg: [String]?
    public let pveversion: String?

    public var cpuPercent: Double {
        min(max(cpu * 100.0, 0.0), 100.0)
    }

    public var memoryPercent: Double {
        guard memory.total > 0 else { return 0 }
        return min(max((Double(memory.used) / Double(memory.total)) * 100.0, 0.0), 100.0)
    }
}

// MARK: - LXC Containers (/api2/json/nodes/{node}/lxc)

public struct LXCContainer: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { vmid }
    public let vmid: Int
    public let name: String?
    public let status: String
    public let cpu: Double?
    public let cpus: Double?
    public let mem: UInt64?
    public let maxmem: UInt64?
    public let uptime: TimeInterval?

    public var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return "CT \(vmid)"
    }

    public var isRunning: Bool {
        status.lowercased() == "running"
    }

    public var memoryRatio: Double {
        guard let mem, let maxmem, maxmem > 0 else { return 0 }
        return min(max(Double(mem) / Double(maxmem), 0), 1)
    }

    public init(
        vmid: Int,
        name: String?,
        status: String,
        cpu: Double? = nil,
        cpus: Double? = nil,
        mem: UInt64? = nil,
        maxmem: UInt64? = nil,
        uptime: TimeInterval? = nil
    ) {
        self.vmid = vmid
        self.name = name
        self.status = status
        self.cpu = cpu
        self.cpus = cpus
        self.mem = mem
        self.maxmem = maxmem
        self.uptime = uptime
    }
}

// MARK: - ZFS Pools (/api2/json/nodes/{node}/disks/zfs)

public struct ZFSPoolSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let health: String
    public let size: UInt64?
    public let alloc: UInt64?
    public let free: UInt64?
    public let frag: Int?
    public let dedup: Double?

    public init(
        name: String,
        health: String,
        size: UInt64? = nil,
        alloc: UInt64? = nil,
        free: UInt64? = nil,
        frag: Int? = nil,
        dedup: Double? = nil
    ) {
        self.name = name
        self.health = health
        self.size = size
        self.alloc = alloc
        self.free = free
        self.frag = frag
        self.dedup = dedup
    }
}

public struct ZFSPoolDetailPayload: Codable, Sendable, Equatable {
    public struct VDevChild: Codable, Sendable, Equatable {
        public let name: String?
        public let state: String?
        public let read: Int?
        public let write: Int?
        public let cksum: Int?
        public let msg: String?
        public let children: [VDevChild]?
    }

    public let name: String?
    public let state: String?
    public let status: String?
    public let action: String?
    public let scan: String?
    public let errors: String?
    public let children: [VDevChild]?
}

public enum ZFSHealthState: String, Sendable, Equatable {
    case online = "ONLINE"
    case degraded = "DEGRADED"
    case faulted = "FAULTED"
    case offline = "OFFLINE"
    case unknown = "UNKNOWN"

    public init(rawHealth: String) {
        switch rawHealth.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "ONLINE": self = .online
        case "DEGRADED": self = .degraded
        case "FAULTED": self = .faulted
        case "OFFLINE", "UNAVAIL", "REMOVED": self = .offline
        default: self = .unknown
        }
    }
}

public struct ZFSPoolStatus: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let health: ZFSHealthState
    public let sizeBytes: UInt64
    public let allocBytes: UInt64
    public let freeBytes: UInt64
    public let fragmentationPercent: Int?
    public let scanSummary: String?
    public let isResilvering: Bool
    public let isScrubbing: Bool
    public let resilverProgressPercent: Double?
    public let errorSummary: String?
    public let readErrors: Int
    public let writeErrors: Int
    public let checksumErrors: Int

    public var usedRatio: Double {
        guard sizeBytes > 0 else { return 0 }
        return min(max(Double(allocBytes) / Double(sizeBytes), 0), 1)
    }

    public var totalIOErrors: Int {
        readErrors + writeErrors + checksumErrors
    }

    public init(
        name: String,
        health: ZFSHealthState,
        sizeBytes: UInt64,
        allocBytes: UInt64,
        freeBytes: UInt64,
        fragmentationPercent: Int? = nil,
        scanSummary: String? = nil,
        isResilvering: Bool = false,
        isScrubbing: Bool = false,
        resilverProgressPercent: Double? = nil,
        errorSummary: String? = nil,
        readErrors: Int = 0,
        writeErrors: Int = 0,
        checksumErrors: Int = 0
    ) {
        self.name = name
        self.health = health
        self.sizeBytes = sizeBytes
        self.allocBytes = allocBytes
        self.freeBytes = freeBytes
        self.fragmentationPercent = fragmentationPercent
        self.scanSummary = scanSummary
        self.isResilvering = isResilvering
        self.isScrubbing = isScrubbing
        self.resilverProgressPercent = resilverProgressPercent
        self.errorSummary = errorSummary
        self.readErrors = readErrors
        self.writeErrors = writeErrors
        self.checksumErrors = checksumErrors
    }
}

// MARK: - Power Action Enums (Opt-In)

public enum LXCPowerAction: String, Sendable, CaseIterable, Identifiable {
    case start
    case stop
    case reboot

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .start: return "Start"
        case .stop: return "Stop"
        case .reboot: return "Restart"
        }
    }

    public var symbolName: String {
        switch self {
        case .start: return "play.fill"
        case .stop: return "stop.fill"
        case .reboot: return "arrow.clockwise"
        }
    }
}

public enum NodePowerAction: String, Sendable, CaseIterable, Identifiable {
    case reboot
    case shutdown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .reboot: return "Restart Node"
        case .shutdown: return "Shutdown Node"
        }
    }

    public var symbolName: String {
        switch self {
        case .reboot: return "arrow.clockwise"
        case .shutdown: return "power"
        }
    }
}

// MARK: - Aggregated Snapshot

public struct ProxmoxSnapshot: Sendable, Equatable {
    public let nodeName: String
    public let availableNodes: [ProxmoxNodeSummary]
    public let cpuPercent: Double
    public let cpuCores: Int
    public let cpuModel: String?
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let uptimeSeconds: TimeInterval
    public let loadAverage: [String]
    public let pveVersion: String?
    public let containers: [LXCContainer]
    public let zfsPools: [ZFSPoolStatus]
    public let fetchedAt: Date

    public var memoryPercent: Double {
        guard memoryTotalBytes > 0 else { return 0 }
        return min(max((Double(memoryUsedBytes) / Double(memoryTotalBytes)) * 100.0, 0.0), 100.0)
    }

    public var hasZFSAlert: Bool {
        zfsPools.contains { $0.health != .online || $0.isResilvering || $0.totalIOErrors > 0 }
    }

    public init(
        nodeName: String,
        availableNodes: [ProxmoxNodeSummary] = [],
        cpuPercent: Double,
        cpuCores: Int,
        cpuModel: String? = nil,
        memoryUsedBytes: UInt64,
        memoryTotalBytes: UInt64,
        uptimeSeconds: TimeInterval,
        loadAverage: [String] = [],
        pveVersion: String? = nil,
        containers: [LXCContainer] = [],
        zfsPools: [ZFSPoolStatus] = [],
        fetchedAt: Date = Date()
    ) {
        self.nodeName = nodeName
        self.availableNodes = availableNodes
        self.cpuPercent = cpuPercent
        self.cpuCores = cpuCores
        self.cpuModel = cpuModel
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.uptimeSeconds = uptimeSeconds
        self.loadAverage = loadAverage
        self.pveVersion = pveVersion
        self.containers = containers
        self.zfsPools = zfsPools
        self.fetchedAt = fetchedAt
    }

    /// Returns containers matching the watched names (case-insensitive substring), preserving watched order.
    public func watchedContainers(matching watchedNames: [String]) -> [WatchedLXCMatch] {
        watchedNames.map { target in
            let lowered = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let match = containers.first { container in
                let name = container.displayName.lowercased()
                return name == lowered || name.contains(lowered)
            }
            return WatchedLXCMatch(queryName: target, container: match)
        }
    }
}

public struct WatchedLXCMatch: Sendable, Equatable, Identifiable {
    public var id: String { queryName.lowercased() }
    public let queryName: String
    public let container: LXCContainer?

    public init(queryName: String, container: LXCContainer?) {
        self.queryName = queryName
        self.container = container
    }
}
