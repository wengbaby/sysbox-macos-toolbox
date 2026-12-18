import Foundation
import Darwin

/// 通过 `getifaddrs` 读取 AF_LINK 计数器（系统级吞吐数据源）。
public enum InterfaceCounterReader {
    public static func read() -> [InterfaceCounters] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var result: [InterfaceCounters] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let ifa = current.pointee
            guard let addr = ifa.ifa_addr, Int32(addr.pointee.sa_family) == AF_LINK,
                  let data = ifa.ifa_data else { continue }
            let name = String(cString: ifa.ifa_name)
            let flags = ifa.ifa_flags
            let info = data.assumingMemoryBound(to: if_data.self).pointee
            result.append(InterfaceCounters(
                name: name,
                bytesIn: info.ifi_ibytes,
                bytesOut: info.ifi_obytes,
                packetsIn: info.ifi_ipackets,
                packetsOut: info.ifi_opackets,
                isUp: (flags & UInt32(IFF_UP)) != 0,
                isRunning: (flags & UInt32(IFF_RUNNING)) != 0,
                isLoopback: (flags & UInt32(IFF_LOOPBACK)) != 0,
                mtu: Int(info.ifi_mtu)
            ))
        }
        return result.sorted { $0.name < $1.name }
    }
}

/// 通过 `getifaddrs` 聚合接口信息（AF_LINK / AF_INET / AF_INET6）。
public enum InterfaceInfoReader {
    public static func read() -> [NetworkInterfaceInfo] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        struct MutableInterface {
            var name: String
            var isUp = false
            var isRunning = false
            var isLoopback = false
            var macAddress: String?
            var ipv4: [IPv4AddressInfo] = []
            var ipv6: [IPv6AddressInfo] = []
            var mtu: Int?
        }
        var table: [String: MutableInterface] = [:]
        var order: [String] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let ifa = current.pointee
            let name = String(cString: ifa.ifa_name)
            guard let addr = ifa.ifa_addr else { continue }
            let family = Int32(addr.pointee.sa_family)
            if table[name] == nil {
                table[name] = MutableInterface(name: name)
                order.append(name)
            }
            switch family {
            case AF_LINK:
                let flags = ifa.ifa_flags
                table[name]?.isUp = (flags & UInt32(IFF_UP)) != 0
                table[name]?.isRunning = (flags & UInt32(IFF_RUNNING)) != 0
                table[name]?.isLoopback = (flags & UInt32(IFF_LOOPBACK)) != 0
                if let data = ifa.ifa_data {
                    let info = data.assumingMemoryBound(to: if_data.self).pointee
                    table[name]?.mtu = Int(info.ifi_mtu)
                }
                if let mac = linkAddress(addr), table[name]?.macAddress == nil {
                    table[name]?.macAddress = mac
                }
            case AF_INET:
                if let v4 = ipv4Address(addr, mask: ifa.ifa_netmask) {
                    table[name]?.ipv4.append(v4)
                }
            case AF_INET6:
                if let v6 = ipv6Address(addr, mask: ifa.ifa_netmask) {
                    table[name]?.ipv6.append(v6)
                }
            default:
                break
            }
        }
        return order.compactMap { name -> NetworkInterfaceInfo? in
            guard let entry = table[name] else { return nil }
            let isVirtual = isVirtualName(name) && !name.hasPrefix("en")
            return NetworkInterfaceInfo(
                name: name,
                isUp: entry.isUp,
                isRunning: entry.isRunning,
                isLoopback: entry.isLoopback,
                isVirtual: isVirtual,
                macAddress: entry.macAddress,
                ipv4Addresses: entry.ipv4,
                ipv6Addresses: entry.ipv6.filter { !$0.address.hasPrefix("fe80:") },
                mtu: entry.mtu,
                typeDescription: NetworkInterfaceInfo.typeDescription(for: name)
            )
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func isVirtualName(_ name: String) -> Bool {
        let prefixes = ["utun", "awdl", "llw", "bridge", "gif", "stf", "anpi", "ap", "vmenet", "feth", "lo"]
        return prefixes.contains(where: { name == $0 || name.hasPrefix($0) })
    }

    private static func linkAddress(_ addr: UnsafePointer<sockaddr>) -> String? {
        let base = UnsafeRawPointer(addr)
        let dl = base.assumingMemoryBound(to: sockaddr_dl.self).pointee
        let nlen = Int(dl.sdl_nlen)
        let alen = Int(dl.sdl_alen)
        guard alen == 6 else { return nil }
        // sockaddr_dl: len(1) family(1) index(2) type(1) nlen(1) alen(1) slen(1) data[...] → data 偏移 8
        let bytes = UnsafeRawBufferPointer(start: base.advanced(by: 8 + nlen), count: 6)
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    private static func ipv4Address(_ addr: UnsafePointer<sockaddr>, mask: UnsafePointer<sockaddr>?) -> IPv4AddressInfo? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let len = socklen_t(addr.pointee.sa_len)
        guard getnameinfo(addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        let address = String(cString: host)
        var maskString = ""
        if let mask {
            var maskHost = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(mask, socklen_t(mask.pointee.sa_len), &maskHost, socklen_t(maskHost.count), nil, 0, NI_NUMERICHOST) == 0 {
                maskString = String(cString: maskHost)
            }
        }
        return IPv4AddressInfo(address: address, netmask: maskString)
    }

    private static func ipv6Address(_ addr: UnsafePointer<sockaddr>, mask: UnsafePointer<sockaddr>?) -> IPv6AddressInfo? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        var address = String(cString: host)
        if let percent = address.firstIndex(of: "%") {
            address = String(address[..<percent])
        }
        var prefix: Int?
        if let mask, Int32(mask.pointee.sa_family) == AF_INET6 {
            let maskPtr = UnsafeRawPointer(mask).assumingMemoryBound(to: sockaddr_in6.self)
            let bytes = withUnsafeBytes(of: maskPtr.pointee.sin6_addr) { Array($0) }
            var count = 0
            for byte in bytes {
                var b = byte
                while b != 0 {
                    count += Int(b & 1)
                    b >>= 1
                }
            }
            prefix = count
        }
        return IPv6AddressInfo(address: address, prefixLength: prefix)
    }
}
