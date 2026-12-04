import Foundation

public struct AppSettings: Codable, Sendable, Equatable {
    // Proxmox VE
    public var proxmoxHostURL: String
    public var proxmoxNodeName: String
    /// Format: user@realm!tokenid (secret stored separately in Keychain)
    public var proxmoxTokenID: String
    public var allowSelfSignedCerts: Bool
    public var watchedContainersCSV: String

    // Disc Ripper Monitor (ARM / HandBrake)
    public var ripperMode: RipperSourceMode
    public var ripperEndpointURL: String
    public var ripperLogPath: String
    public var ripperAllowSelfSignedCerts: Bool
    public var notifyOnRipCompletion: Bool

    // Music / Project Offload
    public var offload: OffloadConfig
    public var notifyOnOffloadCompletion: Bool

    // General
    public var pollIntervalSeconds: Double
    public var demoModeEnabled: Bool

    public init(
        proxmoxHostURL: String = "",
        proxmoxNodeName: String = "",
        proxmoxTokenID: String = "",
        allowSelfSignedCerts: Bool = true,
        watchedContainersCSV: String = "Jellyfin, Nginx, Portainer",
        ripperMode: RipperSourceMode = .httpEndpoint,
        ripperEndpointURL: String = "",
        ripperLogPath: String = "",
        ripperAllowSelfSignedCerts: Bool = false,
        notifyOnRipCompletion: Bool = true,
        offload: OffloadConfig = OffloadConfig(),
        notifyOnOffloadCompletion: Bool = true,
        pollIntervalSeconds: Double = 10.0,
        demoModeEnabled: Bool = false
    ) {
        self.proxmoxHostURL = proxmoxHostURL
        self.proxmoxNodeName = proxmoxNodeName
        self.proxmoxTokenID = proxmoxTokenID
        self.allowSelfSignedCerts = allowSelfSignedCerts
        self.watchedContainersCSV = watchedContainersCSV
        self.ripperMode = ripperMode
        self.ripperEndpointURL = ripperEndpointURL
        self.ripperLogPath = ripperLogPath
        self.ripperAllowSelfSignedCerts = ripperAllowSelfSignedCerts
        self.notifyOnRipCompletion = notifyOnRipCompletion
        self.offload = offload
        self.notifyOnOffloadCompletion = notifyOnOffloadCompletion
        self.pollIntervalSeconds = pollIntervalSeconds
        self.demoModeEnabled = demoModeEnabled
    }

    public var watchedContainerNames: [String] {
        watchedContainersCSV
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var isProxmoxConfigured: Bool {
        !proxmoxHostURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !proxmoxTokenID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var isRipperConfigured: Bool {
        switch ripperMode {
        case .httpEndpoint:
            return !ripperEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .logFile:
            return !ripperLogPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}
