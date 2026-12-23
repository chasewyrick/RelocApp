import Foundation

/// Build-time configuration prepared for the owner's setup:
/// a Windows PC ("PCPERSONAL", running the Reloc2 server) and an
/// iPhone 18 Pro Max (6.9-inch, iOS 27).
///
/// These values are only defaults: the server field in the app stays editable
/// and a saved address always wins over `defaultServerAddress`.
enum AppConfig {
    /// Address tried first when no server has been saved yet.
    /// 192.168.0.162 is this PC's Wi-Fi address on "Wyrick Wi-Fi 6/7".
    static let defaultServerAddress = "192.168.0.162:8464"

    /// Other addresses for the same PC, tried automatically when the current
    /// address is unreachable:
    /// - 192.168.1.114: this PC's Ethernet address on the Starlink LAN
    /// - 100.108.91.0: this PC's Tailscale address (reachable from the iPhone
    ///   when Tailscale is active on both devices)
    static let fallbackServerAddresses = [
        "192.168.1.114:8464",
        "100.108.91.0:8464"
    ]

    /// Address to enter under Wi-Fi → Configure Proxy → Manual on the iPhone,
    /// depending on which network the iPhone is connected to.
    static let proxyHints: [(network: String, address: String)] = [
        ("Wyrick Wi-Fi 6/7", "192.168.0.162:8463"),
        ("Wyrick StarLink", "192.168.1.114:8463")
    ]
}
