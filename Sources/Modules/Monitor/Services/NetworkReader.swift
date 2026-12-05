import Foundation
import XCastKit
import Darwin
import SystemConfiguration
import CoreWLAN

struct InterfaceStats: Identifiable, Equatable, Sendable {
    let name: String, displayName: String
    var inRate: Double, outRate: Double, ipv4: [String], isPrimary: Bool
    var id: String { name }
}

struct WiFiInfo: Equatable, Sendable { var ssid: String?; var rssi: Int }

struct NetworkSample: Equatable, Sendable {
    var primary: String?, primaryDisplayName: String?
    var inRate = 0.0, outRate = 0.0
    var interfaces: [InterfaceStats] = []
    var wifi: WiFiInfo?
    var router: String?
    var primaryInterface: InterfaceStats? { interfaces.first { $0.name == primary } }
}

struct NetProcessRow: Identifiable, Equatable, Sendable {
    let id: String, name: String, pid: Int32, inRate: Double, outRate: Double
}

final class NetworkReader {
    private var previous: [String: (ib: UInt64, ob: UInt64)] = [:]
    private var previousTime: Date?
    private var displayNames: [String: String] = [:]
    private var lastNameRefresh = Date.distantPast
    private let store = SCDynamicStoreCreate(nil, "XCast System Monitor" as CFString, nil, nil)

    func read(includeDetails: Bool = true) -> NetworkSample {
        var s = NetworkSample()
        if let store, let v4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] {
            s.primary = v4["PrimaryInterface"] as? String
            s.router = v4["Router"] as? String
        }
        let counters = readCounters(), now = Date(), dt = previousTime.map { now.timeIntervalSince($0) } ?? 0

        if !includeDetails {
            if let primary = s.primary, let c = counters[primary], let p = previous[primary], dt > 0 {
                s.inRate = c.ib >= p.ib ? Double(c.ib - p.ib) / dt : 0
                s.outRate = c.ob >= p.ob ? Double(c.ob - p.ob) / dt : 0
            }
            previous = counters; previousTime = now
            return s
        }

        refreshDisplayNamesIfNeeded()
        let addresses = readIPv4Addresses()
        var ifaces: [InterfaceStats] = []
        for (name, c) in counters where Self.isInteresting(name) && c.ib + c.ob > 0 {
            let v4 = addresses[name] ?? []
            if v4.isEmpty && name != s.primary { continue }
            let inRate = previous[name].flatMap { dt > 0 && c.ib >= $0.ib ? Double(c.ib - $0.ib) / dt : 0 } ?? 0
            let outRate = previous[name].flatMap { dt > 0 && c.ob >= $0.ob ? Double(c.ob - $0.ob) / dt : 0 } ?? 0
            ifaces.append(InterfaceStats(name: name, displayName: displayNames[name] ?? Self.fallbackName(name),
                                         inRate: inRate, outRate: outRate, ipv4: v4, isPrimary: name == s.primary))
        }
        previous = counters; previousTime = now
        ifaces.sort { $0.isPrimary != $1.isPrimary ? $0.isPrimary : $0.name < $1.name }
        s.interfaces = ifaces
        if let p = s.primaryInterface { s.inRate = p.inRate; s.outRate = p.outRate; s.primaryDisplayName = p.displayName }
        s.wifi = readWiFi()
        return s
    }

    private static func isInteresting(_ name: String) -> Bool {
        ["en", "utun", "bridge", "pdp_ip", "ipsec", "ppp"].contains { name.hasPrefix($0) }
    }

    private static func fallbackName(_ name: String) -> String {
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") { return "VPN (\(name))" }
        return name.hasPrefix("bridge") ? "Bridge (\(name))" : name
    }

    private func refreshDisplayNamesIfNeeded() {
        guard Date().timeIntervalSince(lastNameRefresh) > 60 else { return }
        lastNameRefresh = Date()
        var map: [String: String] = [:]
        for iface in (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? [] {
            if let bsd = SCNetworkInterfaceGetBSDName(iface) as String?,
                let name = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String? { map[bsd] = name }
        }
        displayNames = map
    }

    private func readCounters() -> [String: (ib: UInt64, ob: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
        var result: [String: (ib: UInt64, ob: UInt64)] = [:]
        buf.withUnsafeBytes { raw in
            var offset = 0, nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let h2 = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if if_indextoname(UInt32(h2.ifm_index), &nameBuf) != nil {
                        result[String(nulTerminated: nameBuf)] = (h2.ifm_data.ifi_ibytes, h2.ifm_data.ifi_obytes)
                    }
                }
                offset += msgLen
            }
        }
        return result
    }

    private func readIPv4Addresses() -> [String: [String]] {
        var result: [String: [String]] = [:], ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return result }
        defer { freeifaddrs(ifap) }
        var p = ifap
        while let a = p {
            defer { p = a.pointee.ifa_next }
            guard let sa = a.pointee.ifa_addr, Int32(sa.pointee.sa_family) == AF_INET else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result[String(cString: a.pointee.ifa_name), default: []].append(String(nulTerminated: host))
            }
        }
        return result
    }

    private func readWiFi() -> WiFiInfo? {
        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn(), iface.rssiValue() != 0 else { return nil }
        return WiFiInfo(ssid: iface.ssid(), rssi: iface.rssiValue())
    }

    static func topProcesses() async -> [NetProcessRow] {
        guard let out = await Shell.run("/usr/bin/nettop", ["-P", "-L", "2", "-d", "-s", "1", "-x", "-n", "-J", "bytes_in,bytes_out"], timeout: 4) else { return [] }
        return parseNettop(out)
    }

    static func ping(_ host: String) async -> Double? {
        guard !host.isEmpty, let out = await Shell.run("/sbin/ping", ["-c", "1", "-t", "2", host], timeout: 3) else { return nil }
        return parsePingLatency(out)
    }

    static func parseNettop(_ out: String) -> [NetProcessRow] {
        let lines = out.split(separator: "\n")
        guard let secondHeader = lines.indices.filter({ lines[$0].hasPrefix(",bytes_in") }).dropFirst().first else { return [] }
        return lines[(secondHeader + 1)...].compactMap { line -> NetProcessRow? in
            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { return nil }
            let ident = String(cols[0])
            guard let dot = ident.lastIndex(of: "."), let pid = Int32(ident[ident.index(after: dot)...]) else { return nil }
            let bin = Double(cols[1]) ?? 0, bout = Double(cols[2]) ?? 0
            return bin + bout > 0 ? NetProcessRow(id: ident, name: String(ident[..<dot]), pid: pid, inRate: bin, outRate: bout) : nil
        }.sorted { $0.inRate + $0.outRate > $1.inRate + $1.outRate }
    }

    static func parsePingLatency(_ out: String) -> Double? {
        guard let r = out.range(of: "time=") else { return nil }
        return Double(out[r.upperBound...].prefix { $0.isNumber || $0 == "." })
    }
}
