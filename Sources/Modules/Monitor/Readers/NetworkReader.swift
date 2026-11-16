import Foundation
import XCastKit
import Darwin
import SystemConfiguration
import CoreWLAN

struct InterfaceStats: Identifiable, Equatable, Sendable {
    let name: String
    let displayName: String
    var inRate: Double
    var outRate: Double
    var totalIn: UInt64
    var totalOut: UInt64
    var ipv4: [String]
    var ipv6: [String]
    var mac: String?
    var isPrimary: Bool
    var id: String { name }
}

struct WiFiInfo: Equatable, Sendable {
    var ssid: String?
    var bssid: String?
    var rssi: Int
    var noise: Int
    var txRate: Double
    var channel: Int?
    var band: String?
    var width: String?
    var security: String
    var phyMode: String
    var interfaceName: String
    var signalQuality: Double { max(0, min(1, Double(rssi + 90) / 60)) }
}

struct NetworkSample: Equatable, Sendable {
    var primary: String?
    var primaryDisplayName: String?
    var inRate: Double = 0
    var outRate: Double = 0
    var interfaces: [InterfaceStats] = []
    var wifi: WiFiInfo?
    var router: String?
    var dns: [String] = []

    var primaryInterface: InterfaceStats? { interfaces.first { $0.name == primary } }
}

struct NetProcessRow: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let pid: Int32
    let inRate: Double
    let outRate: Double
}

final class NetworkReader {
    private var previous: [String: (ib: UInt64, ob: UInt64)] = [:]
    private var previousTime: Date?
    private var displayNames: [String: String] = [:]
    private var lastNameRefresh = Date.distantPast
    private let store = SCDynamicStoreCreate(nil, "XCast System Monitor" as CFString, nil, nil)

    func read(includeWiFi: Bool = true) -> NetworkSample {
        var s = NetworkSample()
        refreshDisplayNamesIfNeeded()

        if let store, let v4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] {
            s.primary = v4["PrimaryInterface"] as? String
            s.router = v4["Router"] as? String
        }
        if let store, let dns = SCDynamicStoreCopyValue(store, "State:/Network/Global/DNS" as CFString) as? [String: Any] {
            s.dns = dns["ServerAddresses"] as? [String] ?? []
        }

        let counters = readCounters()
        let addresses = readAddresses()
        let now = Date()
        let dt = previousTime.map { now.timeIntervalSince($0) } ?? 0

        var ifaces: [InterfaceStats] = []
        for (name, c) in counters {
            guard Self.isInteresting(name), c.ib + c.ob > 0 else { continue }
            var inRate = 0.0, outRate = 0.0
            if let p = previous[name], dt > 0 {
                inRate = c.ib >= p.ib ? Double(c.ib - p.ib) / dt : 0
                outRate = c.ob >= p.ob ? Double(c.ob - p.ob) / dt : 0
            }
            let addr = addresses[name]
            let hasAddress = !(addr?.v4.isEmpty ?? true) || !(addr?.v6.isEmpty ?? true)
            if !hasAddress && name != s.primary { continue }
            ifaces.append(InterfaceStats(
                name: name,
                displayName: displayNames[name] ?? Self.fallbackName(name),
                inRate: inRate, outRate: outRate,
                totalIn: c.ib, totalOut: c.ob,
                ipv4: addr?.v4 ?? [], ipv6: addr?.v6 ?? [],
                mac: addr?.mac,
                isPrimary: name == s.primary
            ))
        }
        previous = counters.mapValues { ($0.ib, $0.ob) }
        previousTime = now

        ifaces.sort { a, b in
            if a.isPrimary != b.isPrimary { return a.isPrimary }
            return a.name < b.name
        }
        s.interfaces = ifaces
        if let p = s.primaryInterface {
            s.inRate = p.inRate
            s.outRate = p.outRate
            s.primaryDisplayName = p.displayName
        }
        s.wifi = includeWiFi ? readWiFi() : nil
        return s
    }

    private static func isInteresting(_ name: String) -> Bool {
        let prefixes = ["en", "utun", "bridge", "pdp_ip", "ipsec", "ppp"]
        return prefixes.contains { name.hasPrefix($0) }
    }

    private static func fallbackName(_ name: String) -> String {
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") { return "VPN (\(name))" }
        if name.hasPrefix("bridge") { return "Bridge (\(name))" }
        return name
    }

    private func refreshDisplayNamesIfNeeded() {
        guard Date().timeIntervalSince(lastNameRefresh) > 60 else { return }
        lastNameRefresh = Date()
        var map: [String: String] = [:]
        if let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for iface in all {
                if let bsd = SCNetworkInterfaceGetBSDName(iface) as String?,
                   let name = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String? {
                    map[bsd] = name
                }
            }
        }
        displayNames = map
    }

    private func readCounters() -> [String: (ib: UInt64, ob: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }

        var result: [String: (ib: UInt64, ob: UInt64)] = [:]
        buf.withUnsafeBytes { raw in
            var offset = 0
            var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let h2 = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if if_indextoname(UInt32(h2.ifm_index), &nameBuf) != nil {
                        let name = String(nulTerminated: nameBuf)
                        result[name] = (h2.ifm_data.ifi_ibytes, h2.ifm_data.ifi_obytes)
                    }
                }
                offset += msgLen
            }
        }
        return result
    }

    private func readAddresses() -> [String: (v4: [String], v6: [String], mac: String?)] {
        var result: [String: (v4: [String], v6: [String], mac: String?)] = [:]
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return result }
        defer { freeifaddrs(ifap) }
        var p = ifap
        while let a = p {
            defer { p = a.pointee.ifa_next }
            guard let sa = a.pointee.ifa_addr else { continue }
            let name = String(cString: a.pointee.ifa_name)
            var entry = result[name] ?? ([], [], nil)
            let family = Int32(sa.pointee.sa_family)
            if family == AF_INET || family == AF_INET6 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    var addr = String(nulTerminated: host)
                    if let pct = addr.firstIndex(of: "%") { addr = String(addr[..<pct]) }
                    if family == AF_INET { entry.v4.append(addr) }
                    else if !addr.lowercased().hasPrefix("fe80") { entry.v6.append(addr) }
                }
            } else if family == AF_LINK {
                sa.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { dl in
                    let alen = Int(dl.pointee.sdl_alen)
                    if alen == 6 {
                        let nlen = Int(dl.pointee.sdl_nlen)
                        withUnsafeBytes(of: dl.pointee.sdl_data) { bytes in
                            if nlen + 6 <= bytes.count {
                                let mac = (0..<6).map { String(format: "%02x", bytes[nlen + $0]) }.joined(separator: ":")
                                if mac != "00:00:00:00:00:00" && mac != "02:00:00:00:00:00" { entry.mac = mac }
                            }
                        }
                    }
                }
            }
            result[name] = entry
        }
        return result
    }

    private func readWiFi() -> WiFiInfo? {
        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn() else { return nil }
        let rssi = iface.rssiValue()
        guard rssi != 0 else { return nil }
        var band: String?
        var width: String?
        var channel: Int?
        if let ch = iface.wlanChannel() {
            channel = ch.channelNumber
            switch ch.channelBand {
            case .band2GHz: band = "2.4 GHz"
            case .band5GHz: band = "5 GHz"
            case .band6GHz: band = "6 GHz"
            default: band = nil
            }
            switch ch.channelWidth {
            case .width20MHz: width = "20 MHz"
            case .width40MHz: width = "40 MHz"
            case .width80MHz: width = "80 MHz"
            case .width160MHz: width = "160 MHz"
            default: width = nil
            }
        }
        return WiFiInfo(
            ssid: iface.ssid(),
            bssid: iface.bssid(),
            rssi: rssi,
            noise: iface.noiseMeasurement(),
            txRate: iface.transmitRate(),
            channel: channel,
            band: band,
            width: width,
            security: Self.securityName(iface.security()),
            phyMode: Self.phyName(iface.activePHYMode()),
            interfaceName: iface.interfaceName ?? "en0"
        )
    }

    private static func securityName(_ s: CWSecurity) -> String {
        switch s {
        case .none: return "Open"
        case .WEP: return "WEP"
        case .wpaPersonal, .wpaPersonalMixed: return "WPA Personal"
        case .wpa2Personal: return "WPA2 Personal"
        case .personal: return "Personal"
        case .wpaEnterprise, .wpaEnterpriseMixed: return "WPA Enterprise"
        case .wpa2Enterprise: return "WPA2 Enterprise"
        case .enterprise: return "Enterprise"
        case .wpa3Personal: return "WPA3 Personal"
        case .wpa3Enterprise: return "WPA3 Enterprise"
        case .wpa3Transition: return "WPA2/WPA3"
        case .OWE, .oweTransition: return "Enhanced Open"
        default: return "Unknown"
        }
    }

    private static func phyName(_ m: CWPHYMode) -> String {
        switch m {
        case .mode11a: return "802.11a"
        case .mode11b: return "802.11b"
        case .mode11g: return "802.11g"
        case .mode11n: return "Wi-Fi 4 (802.11n)"
        case .mode11ac: return "Wi-Fi 5 (802.11ac)"
        case .mode11ax: return "Wi-Fi 6 (802.11ax)"
        default: return "—"
        }
    }

    // MARK: - Extras (run on demand while the popover is open)

    /// Per-process bandwidth using `nettop` (two samples, delta mode).
    func topProcesses() -> [NetProcessRow] {
        guard let out = Shell.run("/usr/bin/nettop", ["-P", "-L", "2", "-d", "-s", "1", "-x", "-n", "-J", "bytes_in,bytes_out"], timeout: 4) else { return [] }
        return Self.parseNettop(out)
    }

    /// Round-trip latency in milliseconds.
    func ping(_ host: String) -> Double? {
        guard !host.isEmpty, let out = Shell.run("/sbin/ping", ["-c", "1", "-t", "2", host], timeout: 3) else { return nil }
        return Self.parsePingLatency(out)
    }

    /// Second nettop block is the per-second delta. Rows with no traffic are dropped.
    static func parseNettop(_ out: String) -> [NetProcessRow] {
        let lines = out.split(separator: "\n")
        guard let secondHeader = lines.indices.filter({ lines[$0].hasPrefix(",bytes_in") }).dropFirst().first else { return [] }
        var rows: [NetProcessRow] = []
        for line in lines[(secondHeader + 1)...] {
            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { continue }
            let ident = String(cols[0])
            guard let dot = ident.lastIndex(of: "."), let pid = Int32(ident[ident.index(after: dot)...]) else { continue }
            let bin = Double(cols[1]) ?? 0
            let bout = Double(cols[2]) ?? 0
            guard bin + bout > 0 else { continue }
            rows.append(NetProcessRow(id: ident, name: String(ident[..<dot]), pid: pid, inRate: bin, outRate: bout))
        }
        return rows.sorted { $0.inRate + $0.outRate > $1.inRate + $1.outRate }
    }

    static func parsePingLatency(_ out: String) -> Double? {
        guard let r = out.range(of: "time=") else { return nil }
        let tail = out[r.upperBound...]
        let num = tail.prefix { $0.isNumber || $0 == "." }
        return Double(num)
    }
}
