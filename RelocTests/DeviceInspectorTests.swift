import CoreLocation
import XCTest
@testable import Reloc

final class DeviceInspectorTests: XCTestCase {
    private func info(
        localIP: String? = nil,
        hasTailscale: Bool = false,
        systemProxy: String? = nil,
        systemVersion: String = "27.2"
    ) -> DeviceInfo {
        DeviceInfo(
            modelIdentifier: "iPhone19,7",
            modelName: "iPhone 18 Pro Max",
            systemVersion: systemVersion,
            localIP: localIP,
            hasTailscale: hasTailscale,
            compatibility: DeviceInspector.compatibility(for: systemVersion),
            systemProxy: systemProxy
        )
    }

    // MARK: - OS compatibility (per the Reloc2 README)

    func testCompatibilityMatrix() {
        XCTAssertEqual(DeviceInspector.compatibility(for: "27.0"), .compatible)
        XCTAssertEqual(DeviceInspector.compatibility(for: "27.2.1"), .compatible)
        XCTAssertEqual(DeviceInspector.compatibility(for: "27.3"), .compatible)
        XCTAssertEqual(DeviceInspector.compatibility(for: "27.3.1"), .patched)
        XCTAssertEqual(DeviceInspector.compatibility(for: "27.4"), .patched)

        XCTAssertEqual(DeviceInspector.compatibility(for: "26.0"), .compatible)
        XCTAssertEqual(DeviceInspector.compatibility(for: "26.5"), .compatible)

        XCTAssertEqual(DeviceInspector.compatibility(for: "18.7.12"), .compatible)
        XCTAssertEqual(DeviceInspector.compatibility(for: "18.7.13"), .patched)
        XCTAssertEqual(DeviceInspector.compatibility(for: "18.8"), .patched)

        XCTAssertEqual(DeviceInspector.compatibility(for: "17.7.11"), .compatible)
        XCTAssertEqual(DeviceInspector.compatibility(for: "17.7.12"), .patched)
        XCTAssertEqual(DeviceInspector.compatibility(for: "17.8"), .patched)

        XCTAssertEqual(DeviceInspector.compatibility(for: "16.6"), .unknown)
        XCTAssertEqual(DeviceInspector.compatibility(for: "28.0"), .unknown)
        XCTAssertEqual(DeviceInspector.compatibility(for: "garbage"), .unknown)
    }

    // MARK: - Proxy / server selection

    func testPreferredServerUsesConfiguredProxyHost() {
        // A configured proxy pointing at the Ethernet address wins over the phone's own subnet.
        let proxied = info(localIP: "192.168.0.57", systemProxy: "192.168.1.114:8463")
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: proxied), "192.168.1.114:8464")
        XCTAssertEqual(DeviceInspector.orderedServerAddresses(for: proxied).first, "192.168.1.114:8464")
    }

    func testPreferredServerAcceptsCustomProxyHost() {
        let proxied = info(localIP: "192.168.0.57", systemProxy: "10.1.2.3:8463")
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: proxied), "10.1.2.3:8464")
        XCTAssertEqual(DeviceInspector.orderedServerAddresses(for: proxied).first, "10.1.2.3:8464")
        // Known candidates still follow as fallbacks.
        let ordered = DeviceInspector.orderedServerAddresses(for: proxied)
        XCTAssertTrue(ordered.contains("192.168.0.162:8464"))
        XCTAssertTrue(ordered.contains("192.168.1.114:8464"))
        XCTAssertTrue(ordered.contains("100.108.91.0:8464"))
    }

    func testPreferredServerUsesPhoneSubnetWithoutProxy() {
        let wifi = info(localIP: "192.168.0.57")
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: wifi), "192.168.0.162:8464")

        let starlink = info(localIP: "192.168.1.22")
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: starlink), "192.168.1.114:8464")
    }

    func testPreferredServerUsesTailscaleWhenNoLan() {
        let tailscale = info(localIP: nil, hasTailscale: true)
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: tailscale), "100.108.91.0:8464")
    }

    func testPreferredServerFallsBackToDefault() {
        let unknown = info(localIP: "10.0.0.9")
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: unknown), "192.168.0.162:8464")
    }

    func testOrderedServerAddressesAreUniqueAndComplete() {
        let ordered = DeviceInspector.orderedServerAddresses(for: info(localIP: "192.168.1.22"))
        XCTAssertEqual(ordered.count, 3)
        XCTAssertEqual(ordered[0], "192.168.1.114:8464")
        XCTAssertTrue(ordered.contains("192.168.0.162:8464"))
        XCTAssertTrue(ordered.contains("100.108.91.0:8464"))
    }

    func testProxyAddressDerivation() {
        XCTAssertEqual(DeviceInspector.proxyAddress(forServerAddress: "192.168.1.114:8464"), "192.168.1.114:8463")
        XCTAssertEqual(DeviceInspector.proxyAddress(forServerAddress: "http://192.168.0.162:9000"), "192.168.0.162:8463")
        XCTAssertEqual(DeviceInspector.proxyAddress(forServerAddress: "192.168.0.162"), "192.168.0.162:8463")
    }

    func testProxyPartsParsing() {
        let withPort = DeviceInspector.proxyParts("192.168.0.162:8463")
        XCTAssertEqual(withPort?.host, "192.168.0.162")
        XCTAssertEqual(withPort?.port, 8463)

        let scheme = DeviceInspector.proxyParts("http://192.168.1.114:8463")
        XCTAssertEqual(scheme?.host, "192.168.1.114")
        XCTAssertEqual(scheme?.port, 8463)

        let hostOnly = DeviceInspector.proxyParts("192.168.1.114")
        XCTAssertEqual(hostOnly?.host, "192.168.1.114")
        XCTAssertNil(hostOnly?.port)

        XCTAssertNil(DeviceInspector.proxyParts(nil))
        XCTAssertNil(DeviceInspector.proxyParts(""))
        XCTAssertNil(DeviceInspector.proxyParts("   "))
    }

    func testCustomProxyOnNonRelocPortIsIgnoredForSelection() {
        // Port 8080 is a normal web proxy, not the Reloc proxy on 8463.
        let proxied = info(localIP: "192.168.1.22", systemProxy: "10.9.9.9:8080")
        XCTAssertEqual(DeviceInspector.preferredServerAddress(for: proxied), "192.168.1.114:8464")
    }
}
