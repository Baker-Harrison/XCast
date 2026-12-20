import CoreWLAN
import Darwin
import Foundation
import SystemConfiguration
import XCastKit

struct InterfaceStats: Identifiable, Equatable, Sendable {
    let name: String, displayName: String; var inRate: Double, outRate: Double, ipv4: [String], isPrimary: Bool
    var id: String { name }
}
struct WiFiInfo: Equatable, Sendable { var ssid: String?; var rssi: Int }
struct NetworkSample: Equatable, Sendable {
    var primary: String?, primaryDisplayName: String?, router: String?, wifi: WiFiInfo?, inRate = 0.0, outRate = 0.0, interfaces: [InterfaceStats] = []
    var primaryInterface: InterfaceStats? { interfaces.first { $0.name == primary } }
}
struct NetProcessRow: Identifiable, Equatable, Sendable { let id: String, name: String, pid: Int32, inRate: Double, outRate: Double }

final class NetworkReader {
    private var previous: [String: (ib: UInt64, ob: UInt64)] = [:], previousTime: Date?, displayNames: [String: String] = [:], lastNameRefresh = Date.distantPast
    private let store = SCDynamicStoreCreate(nil, "XCast System Monitor" as CFString, nil, nil)

    func read(includeDetails: Bool = true) -> NetworkSample {
        var s = NetworkSample()
        if let store, let v4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] {
            s.primary = v4["PrimaryInterface"] as? String; s.router = v4["Router"] as? String
        }
        let counters = readCounters(), now = Date(), dt = previousTime.map { now.timeIntervalSince($0) } ?? 0
        func rates(for name: String, _ c: (ib: UInt64, ob: UInt64)) -> (Double, Double) {
            guard dt > 0, let p = previous[name] else { return (0, 0) }
            return (c.ib >= p.ib ? Double(c.ib - p.ib) / dt : 0, c.ob >= p.ob ? Double(c.ob - p.ob) / dt : 0)
        }
        defer { previous = counters; previousTime = now }
        if !includeDetails { if let p = s.primary, let c = counters[p] { (s.inRate, s.outRate) = rates(for: p, c) }; return s }

        if Date().timeIntervalSince(lastNameRefresh) > 60 {
            lastNameRefresh = Date()
            displayNames = Dictionary(uniqueKeysWithValues: ((SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? []).compactMap {
                guard let bsd = SCNetworkInterfaceGetBSDName($0) as String?, let name = SCNetworkInterfaceGetLocalizedDisplayName($0) as String? else { return nil }
                return (bsd, name)
            })
        }
        let addresses = readIPv4Addresses(), interesting = ["en", "utun", "bridge", "pdp_ip", "ipsec", "ppp"]
        s.interfaces = counters.compactMap { name, c -> InterfaceStats? in
            guard interesting.contains(where: { name.hasPrefix($0) }), c.ib + c.ob > 0 else { return nil }
            let v4 = addresses[name] ?? []; guard !v4.isEmpty || name == s.primary else { return nil }
            let (inR, outR) = rates(for: name, c)
            let fallback = (name.hasPrefix("utun") || name.hasPrefix("ipsec")) ? "VPN (\(name))" : (name.hasPrefix("bridge") ? "Bridge (\(name))" : name)
            return InterfaceStats(name: name, displayName: displayNames[name] ?? fallback, inRate: inR, outRate: outR, ipv4: v4, isPrimary: name == s.primary)
        }.sorted { $0.isPrimary != $1.isPrimary ? $0.isPrimary : $0.name < $1.name }

        if let p = s.primaryInterface { s.inRate = p.inRate; s.outRate = p.outRate; s.primaryDisplayName = p.displayName }
        if let iface = CWWiFiClient.shared().interface(), iface.powerOn(), iface.rssiValue() != 0 { s.wifi = WiFiInfo(ssid: iface.ssid(), rssi: iface.rssiValue()) }
        return s
    }

    private func readCounters() -> [String: (ib: UInt64, ob: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len), result: [String: (ib: UInt64, ob: UInt64)] = [:]
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
        buf.withUnsafeBytes { raw in
            var offset = 0, nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self), msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let h2 = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if if_indextoname(UInt32(h2.ifm_index), &nameBuf) != nil { result[String(nulTerminated: nameBuf)] = (h2.ifm_data.ifi_ibytes, h2.ifm_data.ifi_obytes) }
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

    static func topProcesses() async -> [NetProcessRow] {
        await Shell.run("/usr/bin/nettop", ["-P", "-L", "2", "-d", "-s", "1", "-x", "-n", "-J", "bytes_in,bytes_out"], timeout: 4).map(parseNettop) ?? []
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
        out.range(of: "time=").flatMap { Double(out[$0.upperBound...].prefix { $0.isNumber || $0 == "." }) }
    }
}
