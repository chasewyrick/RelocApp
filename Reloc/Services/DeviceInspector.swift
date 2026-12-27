import CFNetwork
import Darwin
import Foundation
import UIKit

/// Whether this iOS version is still affected by the certificate bug Reloc2
/// relies on, or already carries Apple's fix.
enum OSCompatibility: Equatable {
    case compatible
    case patched
    case unknown
}

/// Details read from the iPhone at runtime, used by the Auto-Configure card.
struct DeviceInfo: Equatable {
    let modelIdentifier: String
    let modelName: String
    let systemVersion: String
    let localIP: String?
    let hasTailscale: Bool
    let compatibility: OSCompatibility
    let systemProxy: String?

    var networkText: String {
        if let localIP = localIP {
            return "Wi-Fi \(localIP)"
        }
        if hasTailscale {
            return "Tailscale"
        }
        return "No Wi-Fi address"
    }
}

/// Reads device details that are available to any sandboxed iOS app:
/// model identifier, iOS version, local IPv4 addresses and the system proxy.
enum DeviceInspector {
    @MainActor
    static func inspect() -> DeviceInfo {
        let identifier = modelIdentifier()
        let version = UIDevice.current.systemVersion
        let interfaces = ipv4Interfaces()
        let lan = interfaces.first { $0.name.hasPrefix("en") && !$0.address.hasPrefix("169.254.") }
        let hasTailscale = interfaces.contains { interface in
            (interface.name.hasPrefix("utun") || interface.name.hasPrefix("ipsec"))
                && isTailscaleIP(interface.address)
        }
        return DeviceInfo(
            modelIdentifier: identifier,
            modelName: modelName(for: identifier),
            systemVersion: version,
            localIP: lan?.address,
            hasTailscale: hasTailscale,
            compatibility: compatibility(for: version),
            systemProxy: systemProxy()
        )
    }

    // MARK: - Model

    private static func modelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        let identifier = withUnsafeBytes(of: &info.machine) { raw -> String in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        return identifier.isEmpty ? "iPhone" : identifier
    }

    private static func modelName(for identifier: String) -> String {
        if let name = modelNames[identifier] { return name }
        return identifier
    }

    /// Marketing names for common identifiers. Unknown identifiers are shown as-is.
    private static let modelNames: [String: String] = [
        "iPhone19,3": "iPhone 18 Pro Max",
        "iPhone19,7": "iPhone 18 Pro Max",
        "iPhone19,2": "iPhone 18 Pro",
        "iPhone19,4": "iPhone Duo",
        "iPhone18,1": "iPhone 17 Pro",
        "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,3": "iPhone 17",
        "iPhone18,4": "iPhone Air",
        "iPhone18,5": "iPhone 17e",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus"
    ]

    // MARK: - OS compatibility (per the Reloc2 README)

    /// Reloc2 lists fixes in iOS/iPadOS 27.3.1, 18.7.13 and 17.7.12 and later.
    /// Unpatched examples explicitly backed by the project: 26.x and 27.0–27.3.
    static func compatibility(for version: String) -> OSCompatibility {
        let numbers = version.split(separator: ".").compactMap { Int($0) }
        guard let major = numbers.first else { return .unknown }
        let minor = numbers.count > 1 ? numbers[1] : 0
        let patch = numbers.count > 2 ? numbers[2] : 0
        switch major {
        case 27:
            if minor > 3 || (minor == 3 && patch >= 1) { return .patched }
            return .compatible
        case 26:
            return .compatible
        case 18:
            if minor > 7 || (minor == 7 && patch >= 13) { return .patched }
            return .compatible
        case 17:
            if minor > 7 || (minor == 7 && patch >= 12) { return .patched }
            return .compatible
        default:
            return .unknown
        }
    }

    // MARK: - Network interfaces

    private struct InterfaceAddress {
        let name: String
        let address: String
    }

    private static func ipv4Interfaces() -> [InterfaceAddress] {
        var results: [InterfaceAddress] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return results }
        defer { freeifaddrs(ifaddr) }

        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    address,
                    socklen_t(address.pointee.sa_len),
                    &host,
                    socklen_t(host.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if result == 0 {
                    results.append(InterfaceAddress(
                        name: String(cString: interface.ifa_name),
                        address: String(cString: host)
                    ))
                }
            }
            pointer = interface.ifa_next
        }
        return results
    }

    private static func isTailscaleIP(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 100 && (64...127).contains(parts[1])
    }

    // MARK: - System proxy

    /// Returns the proxy currently configured on the iPhone (for example
    /// "192.168.0.162:8463"), or nil when no HTTP/HTTPS proxy is enabled.
    private static func systemProxy() -> String? {
        guard let unmanaged = CFNetworkCopySystemProxySettings() else { return nil }
        let settings = unmanaged.takeRetainedValue() as NSDictionary

        func proxyString(enableKey: String, hostKey: String, portKey: String) -> String? {
            let enabled = (settings[enableKey] as? NSNumber)?.boolValue ?? false
            guard enabled, let host = settings[hostKey] as? String, !host.isEmpty else { return nil }
            let port = (settings[portKey] as? NSNumber)?.intValue ?? 0
            return port > 0 ? "\(host):\(port)" : host
        }

        // iOS exposes the HTTP proxy keys and uses them for the Wi-Fi proxy setting.
        return proxyString(
            enableKey: kCFNetworkProxiesHTTPEnable as String,
            hostKey: kCFNetworkProxiesHTTPProxy as String,
            portKey: kCFNetworkProxiesHTTPPort as String
        )
    }

    // MARK: - Server address selection

    /// Picks the server address that matches how this iPhone reaches the PC:
    /// the host of the configured Wi-Fi proxy first, then the same subnet as
    /// the iPhone, then Tailscale, then the configured default.
    static func preferredServerAddress(for info: DeviceInfo) -> String {
        let all = [AppConfig.defaultServerAddress] + AppConfig.fallbackServerAddresses

        // 1. A configured Wi-Fi proxy points straight at the server host.
        if let proxy = proxyParts(info.systemProxy) {
            if let exact = all.first(where: { host(of: $0) == proxy.host }) {
                return exact
            }
            if proxy.port == nil || proxy.port == 8463 {
                return "\(proxy.host):8464"
            }
        }

        // 2. A candidate on the iPhone's own subnet.
        if let localIP = info.localIP, let prefix = ipPrefix(localIP) {
            if let match = all.first(where: { address in
                guard let host = host(of: address) else { return false }
                return ipPrefix(host) == prefix
            }) {
                return match
            }
        }

        // 3. Tailscale.
        if info.hasTailscale {
            if let tailscale = all.first(where: { address in
                guard let host = host(of: address) else { return false }
                return isTailscaleIP(host)
            }) {
                return tailscale
            }
        }

        // 4. Configured default.
        return AppConfig.defaultServerAddress
    }

    /// All candidates in the order Auto-Configure should try them.
    static func orderedServerAddresses(for info: DeviceInfo) -> [String] {
        let preferred = preferredServerAddress(for: info)
        var ordered: [String] = [preferred]
        for address in [AppConfig.defaultServerAddress] + AppConfig.fallbackServerAddresses
        where !ordered.contains(address) {
            ordered.append(address)
        }
        return ordered
    }

    /// Splits a proxy string such as "192.168.0.162:8463" into host and port.
    static func proxyParts(_ proxy: String?) -> (host: String, port: Int?)? {
        guard let proxy = proxy?.trimmingCharacters(in: .whitespacesAndNewlines), !proxy.isEmpty else {
            return nil
        }
        let withScheme = proxy.contains("://") ? proxy : "http://\(proxy)"
        guard let url = URL(string: withScheme), let host = url.host, !host.isEmpty else {
            return nil
        }
        return (host, url.port)
    }

    /// The proxy address (port 8463) on the same host as a server address.
    static func proxyAddress(forServerAddress address: String) -> String {
        let host = host(of: address) ?? address
        return "\(host):8463"
    }

    private static func host(of address: String) -> String? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let withScheme = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        if let url = URL(string: withScheme), let host = url.host, !host.isEmpty {
            return host
        }
        return nil
    }

    private static func ipPrefix(_ ip: String) -> String? {
        let parts = ip.split(separator: ".").map { String($0) }
        guard parts.count >= 3 else { return nil }
        return parts.prefix(3).joined(separator: ".")
    }
}
