import Foundation
import Testing
@testable import RackTrayCore

@Suite("Proxmox Decoding & Aggregation")
struct ProxmoxDecodingTests {
    @Test("Decodes node status CPU and memory accurately")
    func decodesNodeStatus() throws {
        let json = """
        {
          "data": {
            "cpu": 0.245,
            "cpuinfo": { "cpus": 16, "cores": 8, "sockets": 1, "model": "AMD Ryzen 7" },
            "memory": { "used": 34359738368, "total": 68719476736, "free": 34359738368 },
            "uptime": 86400,
            "loadavg": ["0.85", "0.72", "0.60"],
            "pveversion": "pve-manager/8.3.2"
          }
        }
        """

        let envelope = try JSONDecoder().decode(
            ProxmoxEnvelope<ProxmoxNodeStatusPayload>.self,
            from: Data(json.utf8)
        )

        #expect(abs(envelope.data.cpuPercent - 24.5) < 0.01)
        #expect(abs(envelope.data.memoryPercent - 50.0) < 0.01)
        #expect(envelope.data.cpuinfo?.cpus == 16)
        #expect(envelope.data.pveversion == "pve-manager/8.3.2")
    }

    @Test("Matches watched LXC containers (Jellyfin, Nginx, Portainer)")
    func matchesWatchedContainers() throws {
        let json = """
        {
          "data": [
            { "vmid": 101, "name": "jellyfin", "status": "running", "cpu": 0.12, "mem": 2147483648, "maxmem": 4294967296 },
            { "vmid": 102, "name": "nginx-proxy-manager", "status": "running", "cpu": 0.01, "mem": 268435456, "maxmem": 1073741824 },
            { "vmid": 103, "name": "portainer", "status": "stopped", "cpu": 0.0, "mem": 0, "maxmem": 1073741824 }
          ]
        }
        """

        let envelope = try JSONDecoder().decode(
            ProxmoxEnvelope<[LXCContainer]>.self,
            from: Data(json.utf8)
        )

        let snapshot = ProxmoxSnapshot(
            nodeName: "pve",
            cpuPercent: 10,
            cpuCores: 8,
            memoryUsedBytes: 1024,
            memoryTotalBytes: 2048,
            uptimeSeconds: 100,
            containers: envelope.data
        )

        let watched = snapshot.watchedContainers(matching: ["Jellyfin", "Nginx", "Portainer", "MissingApp"])
        #expect(watched.count == 4)
        #expect(watched[0].container?.vmid == 101)
        #expect(watched[0].container?.isRunning == true)
        #expect(watched[1].container?.vmid == 102)
        #expect(watched[2].container?.vmid == 103)
        #expect(watched[2].container?.isRunning == false)
        #expect(watched[3].container == nil)
    }

    @Test("Detects ZFS DEGRADED pool, active resilver percentage, and leaf vdev errors")
    func combinesZFSPoolAndResilverStatus() throws {
        let summary = ZFSPoolSummary(
            name: "tank",
            health: "DEGRADED",
            size: 16_000_000_000_000,
            alloc: 8_000_000_000_000,
            free: 8_000_000_000_000,
            frag: 12,
            dedup: 1.0
        )

        let detailJSON = """
        {
          "name": "tank",
          "state": "DEGRADED",
          "scan": "resilver in progress since Fri Dec 4 01:00:00 2026\\n 4.21T scanned, 2.50T issued, 42.75% done, 01:15:20 to go",
          "errors": "No known data errors",
          "children": [
            {
              "name": "raidz1-0",
              "state": "DEGRADED",
              "read": 1,
              "write": 0,
              "cksum": 3,
              "children": [
                { "name": "sda", "state": "ONLINE", "read": 0, "write": 0, "cksum": 0 },
                { "name": "sdb", "state": "DEGRADED", "read": 1, "write": 0, "cksum": 3 }
              ]
            }
          ]
        }
        """

        let detail = try JSONDecoder().decode(ZFSPoolDetailPayload.self, from: Data(detailJSON.utf8))
        let combined = ProxmoxService.combineZFSPool(summary: summary, detail: detail)

        #expect(combined.health == .degraded)
        #expect(combined.isResilvering == true)
        #expect(combined.isScrubbing == false)
        #expect(combined.resilverProgressPercent == 42.75)
        #expect(combined.readErrors == 1)
        #expect(combined.writeErrors == 0)
        #expect(combined.checksumErrors == 3)
        #expect(combined.errorSummary == nil)
    }

    @Test("Normalizes Proxmox URL and authorization header")
    func normalizesURLAndAuthHeader() throws {
        let url = try ProxmoxService.normalizeBaseURL("192.168.1.10:8006/")
        #expect(url.absoluteString == "https://192.168.1.10:8006")

        let header = try ProxmoxService.buildAuthorizationHeader(
            tokenID: "PVEAPIToken=root@pam!racktray",
            tokenSecret: "secret-uuid-1234"
        )
        #expect(header == "PVEAPIToken=root@pam!racktray=secret-uuid-1234")
    }

    @Test("Builds Proxmox LXC and Node power action paths and request bodies")
    func buildsPowerActionPathsAndBodies() {
        #expect(ProxmoxService.lxcPowerActionPath(node: "pve-01", vmid: 101, action: .start) == "/api2/json/nodes/pve-01/lxc/101/status/start")
        #expect(ProxmoxService.lxcPowerActionPath(node: "pve-01", vmid: 101, action: .stop) == "/api2/json/nodes/pve-01/lxc/101/status/stop")
        #expect(ProxmoxService.lxcPowerActionPath(node: "pve-01", vmid: 101, action: .reboot) == "/api2/json/nodes/pve-01/lxc/101/status/reboot")
        #expect(ProxmoxService.nodePowerActionBody(action: .reboot) == "command=reboot")
        #expect(ProxmoxService.nodePowerActionBody(action: .shutdown) == "command=shutdown")
    }
}
