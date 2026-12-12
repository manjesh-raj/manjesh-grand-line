// Grand Line - native macOS app.
//
// FR5-S-05 of full review 5: where the daily TLS check may run.
//
// The check opens a TLS connection to each host it probes, with the host's
// name in the clear. From a home or cafe network that tells the resolver and
// anyone on the path the names of internal hosts, and a connection to a
// production host on 443 from an unknown address can raise an alert on the
// other side. So the check runs only on a network the person has marked as
// trusted, and, when they ask for it, only while a VPN is connected. Which
// hosts it probes is the other half, kept in `ExpiryState`.
//
// **What "this network" is.** The router the Mac's primary interface sends
// through, named by its hardware address, which a cafe's router does not
// share with the one at home even when both are 192.168.1.1. When the
// router's hardware address cannot be read (no ARP entry yet, right after a
// wake), the network is named by the router's address and the DNS domain
// the network handed out instead. That is a different id, so a network
// trusted by its hardware address reads as not trusted until the address can
// be read again: the check is skipped and tried again on the next tick, which
// is the safe way round. The Wi-Fi name is not used, because macOS shows it
// only to an app with Location Services, which this app does not ask for.
//
// **What "a VPN" is.** A tunnel-type interface (`utun`, `ppp`, `ipsec` and
// the like) that is up and carries an IPv4 address or a routable IPv6 one.
// macOS keeps several `utun` interfaces of its own with only a link-local
// IPv6 address, which is why that is the test.
//
// Nothing here sends a packet: the router's hardware address comes from the
// kernel's ARP table, and the rest from the system's own network state.

import Darwin
import Foundation
import SystemConfiguration

/// One network, as the expiry check names it.
struct ExpiryNetwork: Equatable {
    /// Stable across visits: `router-mac:<mac>`, or `router:<ip>|domain:<domain>`.
    var id: String
    /// What the Keys tab shows: "home.lan · router 192.168.1.1".
    var name: String

    /// The id and the name from what the system reported. Pure, so the self
    /// test can pin it.
    static func make(router: String, interface: String, routerMAC: String?, domain: String?) -> ExpiryNetwork {
        let domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let usableDomain = domain.flatMap { $0.isEmpty ? nil : $0 }
        let id = routerMAC.map { "router-mac:\($0.lowercased())" } ?? "router:\(router)|domain:\(usableDomain ?? "")"
        let name = [usableDomain, "router \(router) on \(interface)"].compactMap { $0 }.joined(separator: " \u{00B7} ")
        return ExpiryNetwork(id: id, name: name)
    }
}

/// A network the person marked as one the TLS check may run on.
struct ExpiryTrustedNetwork: Codable, Equatable {
    var id: String
    /// The name it had when it was trusted, for the person to recognise.
    var name: String
}

/// FR5-S-05: whether the TLS check may run now.
enum ExpiryTLSGate {

    enum Verdict: Equatable {
        case run
        /// Skipped, with the reason already phrased for the Keys tab.
        case skip(String)
    }

    static let noVPN = "no VPN is connected"
    static let noNetwork = "this Mac is not on a network"
    static let untrusted = "this network is not one you trust"

    static func verdict(network: ExpiryNetwork?, trusted: [ExpiryTrustedNetwork],
                        requiresVPN: Bool, vpnConnected: Bool) -> Verdict {
        if requiresVPN, !vpnConnected { return .skip(noVPN) }
        guard let network else { return .skip(noNetwork) }
        guard trusted.contains(where: { $0.id == network.id }) else { return .skip(untrusted) }
        return .run
    }
}

/// Reads the current network and whether a VPN is up. No packet is sent.
enum ExpiryNetworkReader {

    /// The network the primary interface is on, or nil when there is none.
    static func current() -> ExpiryNetwork? {
        guard let store = SCDynamicStoreCreate(nil, "GrandLine.expiry" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let router = global["Router"] as? String, !router.isEmpty,
              let interface = global["PrimaryInterface"] as? String else { return nil }
        var domain: String?
        if let service = global["PrimaryService"] as? String,
           let dns = SCDynamicStoreCopyValue(store, "State:/Network/Service/\(service)/DNS" as CFString) as? [String: Any] {
            domain = dns["DomainName"] as? String ?? (dns["SearchDomains"] as? [String])?.first
        }
        return ExpiryNetwork.make(router: router, interface: interface,
                                  routerMAC: hardwareAddress(of: router), domain: domain)
    }

    /// The interface names a VPN client uses.
    static let tunnelPrefixes = ["utun", "ppp", "ipsec", "tun", "tap", "wg", "gpd", "zt"]

    /// Whether a tunnel-type interface is up with an address that routes.
    static func vpnConnected() -> Bool {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return false }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let name = String(cString: entry.pointee.ifa_name)
            let flags = Int32(entry.pointee.ifa_flags)
            guard tunnelPrefixes.contains(where: { name.hasPrefix($0) }),
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0,
                  let address = entry.pointee.ifa_addr else { continue }
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                return true
            case AF_INET6:
                let routable = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { six -> Bool in
                    let bytes = six.pointee.sin6_addr.__u6_addr.__u6_addr8
                    // fe80::/10 is link-local, which every macOS utun has.
                    return !(bytes.0 == 0xfe && bytes.1 & 0xc0 == 0x80)
                }
                if routable { return true }
            default:
                continue
            }
        }
        return false
    }

    /// The hardware address the kernel's ARP table holds for `ip`, as
    /// lowercase colon-separated hex, or nil.
    static func hardwareAddress(of ip: String) -> String? {
        var target = in_addr()
        guard inet_pton(AF_INET, ip, &target) == 1 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO]
        var needed = 0
        guard sysctl(&mib, u_int(mib.count), nil, &needed, nil, 0) == 0, needed > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: needed)
        guard sysctl(&mib, u_int(mib.count), &buffer, &needed, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw -> String? in
            // Route messages pad each socket address to four bytes on Darwin.
            func rounded(_ length: Int) -> Int { length > 0 ? 1 + ((length - 1) | 3) : 4 }
            var offset = 0
            while offset + MemoryLayout<rt_msghdr>.size <= needed {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
                let length = Int(header.rtm_msglen)
                guard length > 0 else { break }
                defer { offset += length }
                let inetOffset = offset + MemoryLayout<rt_msghdr>.size
                guard inetOffset + MemoryLayout<sockaddr_in>.size <= needed else { continue }
                let inet = raw.loadUnaligned(fromByteOffset: inetOffset, as: sockaddr_in.self)
                guard inet.sin_addr.s_addr == target.s_addr else { continue }
                let linkOffset = inetOffset + rounded(Int(inet.sin_len))
                guard linkOffset + MemoryLayout<sockaddr_dl>.size <= needed else { continue }
                let link = raw.loadUnaligned(fromByteOffset: linkOffset, as: sockaddr_dl.self)
                guard link.sdl_alen == 6 else { continue }
                let dataOffset = linkOffset + MemoryLayout<sockaddr_dl>.offset(of: \sockaddr_dl.sdl_data)! + Int(link.sdl_nlen)
                guard dataOffset + 6 <= needed else { continue }
                let bytes = (0..<6).map { raw[dataOffset + $0] }
                guard bytes.contains(where: { $0 != 0 }) else { continue }
                return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
            }
            return nil
        }
    }
}
