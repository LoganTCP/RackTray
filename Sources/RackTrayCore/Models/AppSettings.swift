import Foundation

public struct AppSettings: Codable, Sendable, Equatable {
    // Proxmox VE
    public var proxmoxHostURL: String
    public var proxmoxNodeName: String
    /// Format: user@realm!tokenid (secret stored separately in Keychain)
    public var proxmoxTokenID: String
    public var allowSelfSignedCerts: Bool
    public var watchedContainersCSV: String

    // Disc Ripper Monitor (ARM / Combined)
    public var ripperMode: RipperSourceMode
    public var ripperEndpointURL: String
    public var ripperLogPath: String
    public var ripperAllowSelfSignedCerts: Bool
    public var notifyOnRipCompletion: Bool

    // Separate HandBrake Server (optional — e.g. Docker container on Proxmox)
    public var handBrake: HandBrakeConfig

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
        handBrake: HandBrakeConfig = HandBrakeConfig(),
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
        self.handBrake = handBrake
        self.offload = offload
        self.notifyOnOffloadCompletion = notifyOnOffloadCompletion
        self.pollIntervalSeconds = pollIntervalSeconds
        self.demoModeEnabled = demoModeEnabled
    }

    // Backward-compatible decoder so existing v1.0.0 UserDefaults payloads decode seamlessly
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.proxmoxHostURL = try c.decodeIfPresent(String.self, forKey: .proxmoxHostURL) ?? ""
        self.proxmoxNodeName = try c.decodeIfPresent(String.self, forKey: .proxmoxNodeName) ?? ""
        self.proxmoxTokenID = try c.decodeIfPresent(String.self, forKey: .proxmoxTokenID) ?? ""
        self.allowSelfSignedCerts = try c.decodeIfPresent(Bool.self, forKey: .allowSelfSignedCerts) ?? true
        self.watchedContainersCSV = try c.decodeIfPresent(String.self, forKey: .watchedContainersCSV) ?? "Jellyfin, Nginx, Portainer"
        self.ripperMode = try c.decodeIfPresent(RipperSourceMode.self, forKey: .ripperMode) ?? .httpEndpoint
        self.ripperEndpointURL = try c.decodeIfPresent(String.self, forKey: .ripperEndpointURL) ?? ""
        self.ripperLogPath = try c.decodeIfPresent(String.self, forKey: .ripperLogPath) ?? ""
        self.ripperAllowSelfSignedCerts = try c.decodeIfPresent(Bool.self, forKey: .ripperAllowSelfSignedCerts) ?? false
        self.notifyOnRipCompletion = try c.decodeIfPresent(Bool.self, forKey: .notifyOnRipCompletion) ?? true
        self.handBrake = try c.decodeIfPresent(HandBrakeConfig.self, forKey: .handBrake) ?? HandBrakeConfig()
        self.offload = try c.decodeIfPresent(OffloadConfig.self, forKey: .offload) ?? OffloadConfig()
        self.notifyOnOffloadCompletion = try c.decodeIfPresent(Bool.self, forKey: .notifyOnOffloadCompletion) ?? true
        self.pollIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .pollIntervalSeconds) ?? 10.0
        self.demoModeEnabled = try c.decodeIfPresent(Bool.self, forKey: .demoModeEnabled) ?? false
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

    public var isHandBrakeConfigured: Bool {
        handBrake.isConfigured
    }
}
