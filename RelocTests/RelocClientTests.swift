import XCTest
@testable import Reloc

final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = MockURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class RelocClientTests: XCTestCase {
    private var capturedURLs: [URL] = []
    private let lock = NSLock()

    override func setUp() {
        super.setUp()
        capturedURLs = []
        MockURLProtocol.handler = nil
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeClient(_ address: String = "http://192.168.0.162:8464") -> RelocClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return RelocClient(baseURL: URL(string: address)!, session: session)
    }

    private func capture(_ request: URLRequest) {
        lock.lock()
        defer { lock.unlock() }
        if let url = request.url {
            capturedURLs.append(url)
        }
    }

    private func lastCapturedURL() -> URL? {
        lock.lock()
        defer { lock.unlock() }
        return capturedURLs.last
    }

    private func respond(_ request: URLRequest, status: Int = 200, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        return (response, Data(body.utf8))
    }

    private func lastQueryItems() -> [String: String] {
        guard let url = lastCapturedURL(),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return [:]
        }
        var result: [String: String] = [:]
        for item in items {
            if let value = item.value {
                result[item.name] = value
            }
        }
        return result
    }

    // MARK: - Address parsing

    func testBaseURLParsing() {
        let hostOnly = RelocClient.baseURL(from: "192.168.1.50")
        XCTAssertEqual(hostOnly?.scheme, "http")
        XCTAssertEqual(hostOnly?.host, "192.168.1.50")
        XCTAssertEqual(hostOnly?.port, 8464)
        XCTAssertEqual(hostOnly?.path, "")

        let trimmed = RelocClient.baseURL(from: " 192.168.1.50:8464 ")
        XCTAssertEqual(trimmed?.host, "192.168.1.50")
        XCTAssertEqual(trimmed?.port, 8464)

        let customPort = RelocClient.baseURL(from: "192.168.1.50:9000")
        XCTAssertEqual(customPort?.port, 9000)

        let withPath = RelocClient.baseURL(from: "http://192.168.1.50:8464/some/path?x=1#frag")
        XCTAssertEqual(withPath?.host, "192.168.1.50")
        XCTAssertEqual(withPath?.port, 8464)
        XCTAssertEqual(withPath?.path, "")
        XCTAssertNil(withPath?.query)
        XCTAssertNil(withPath?.fragment)

        let https = RelocClient.baseURL(from: "https://reloc.example.com")
        XCTAssertEqual(https?.scheme, "https")
        XCTAssertEqual(https?.host, "reloc.example.com")
        XCTAssertEqual(https?.port, 8464)

        XCTAssertNil(RelocClient.baseURL(from: ""))
        XCTAssertNil(RelocClient.baseURL(from: "   "))
        XCTAssertNil(RelocClient.baseURL(from: "ftp://192.168.1.50"))
        XCTAssertNil(RelocClient.baseURL(from: "http://"))
    }

    // MARK: - Query

    func testQueryReturnsSavedLocation() async throws {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(
                request,
                body: #"{"success":true,"longitude":139.6503,"latitude":35.6762,"accuracy":25,"randomRadius":0,"updatedAt":"2026-12-24T04:00:06.693+08:00"}"#
            )
        }

        let saved = try await makeClient().currentLocation()

        XCTAssertEqual(saved?.latitude ?? 0, 35.6762, accuracy: 0.000001)
        XCTAssertEqual(saved?.longitude ?? 0, 139.6503, accuracy: 0.000001)
        XCTAssertEqual(saved?.accuracy, 25)
        XCTAssertEqual(saved?.randomRadius ?? -1, 0, accuracy: 0.000001)
        XCTAssertEqual(saved?.coordinateText, "35.67620, 139.65030")

        let url = try XCTUnwrap(lastCapturedURL())
        XCTAssertEqual(url.path, "/reloc-settings/save")
        XCTAssertEqual(lastQueryItems()["action"], "query")
    }

    func testQueryEmptyStateReturnsNil() async throws {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(request, body: #"{"success":false,"error":"no saved coordinate"}"#)
        }

        let saved = try await makeClient().currentLocation()
        XCTAssertNil(saved)
    }

    // MARK: - Save / clear

    func testSetLocationSendsExpectedParameters() async throws {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(
                request,
                body: #"{"success":true,"longitude":2.3522,"latitude":48.8566,"accuracy":40,"randomRadius":12.5}"#
            )
        }

        let saved = try await makeClient("http://192.168.1.114:8464").setLocation(
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 40,
            randomRadius: 12.5
        )

        XCTAssertEqual(saved.latitude, 48.8566, accuracy: 0.000001)
        XCTAssertEqual(saved.longitude, 2.3522, accuracy: 0.000001)
        XCTAssertEqual(saved.accuracy, 40)
        XCTAssertEqual(saved.randomRadius, 12.5, accuracy: 0.000001)

        let url = try XCTUnwrap(lastCapturedURL())
        XCTAssertEqual(url.host, "192.168.1.114")
        XCTAssertEqual(url.path, "/reloc-settings/save")
        let items = lastQueryItems()
        XCTAssertEqual(items["lon"], "2.3522000")
        XCTAssertEqual(items["lat"], "48.8566000")
        XCTAssertEqual(items["acc"], "40")
        XCTAssertEqual(items["randomRadius"], "12.5000000")
        XCTAssertNil(items["action"])
    }

    func testSetLocationClampsAccuracyAndRadius() async throws {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(
                request,
                body: #"{"success":true,"longitude":10,"latitude":20,"accuracy":25,"randomRadius":0}"#
            )
        }

        _ = try await makeClient().setLocation(latitude: 20, longitude: 10, accuracy: 0, randomRadius: -5)

        let items = lastQueryItems()
        XCTAssertEqual(items["acc"], "1")
        XCTAssertEqual(items["randomRadius"], "0.0000000")
    }

    func testSetLocationServerErrorThrows() async {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(request, body: #"{"success":false,"error":"coordinates out of range"}"#)
        }

        do {
            _ = try await makeClient().setLocation(latitude: 200, longitude: 0, accuracy: 25, randomRadius: 0)
            XCTFail("Expected an error")
        } catch let error as RelocClientError {
            XCTAssertEqual(error.errorDescription, "coordinates out of range")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testClearLocationSendsClearAction() async throws {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(request, body: #"{"success":true}"#)
        }

        try await makeClient().clearLocation()

        let url = try XCTUnwrap(lastCapturedURL())
        XCTAssertEqual(url.path, "/reloc-settings/save")
        XCTAssertEqual(lastQueryItems()["action"], "clear")
    }

    func testClearLocationServerErrorThrows() async {
        MockURLProtocol.handler = { request in
            self.capture(request)
            return self.respond(request, body: #"{"success":false,"error":"clear failed"}"#)
        }

        do {
            try await makeClient().clearLocation()
            XCTFail("Expected an error")
        } catch let error as RelocClientError {
            XCTAssertEqual(error.errorDescription, "clear failed")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Failures

    func testInvalidHTTPStatusThrowsInvalidResponse() async {
        MockURLProtocol.handler = { request in
            self.respond(request, status: 500, body: "Internal Server Error")
        }

        do {
            _ = try await makeClient().currentLocation()
            XCTFail("Expected an error")
        } catch let error as RelocClientError {
            XCTAssertEqual(error.errorDescription, "The server sent an unexpected response. Make sure the address points to the Reloc server.")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMalformedJSONThrowsInvalidResponse() async {
        MockURLProtocol.handler = { request in
            self.respond(request, body: "<html>not the reloc server</html>")
        }

        do {
            _ = try await makeClient().currentLocation()
            XCTFail("Expected an error")
        } catch let error as RelocClientError {
            XCTAssertEqual(error.errorDescription, "The server sent an unexpected response. Make sure the address points to the Reloc server.")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTransportErrorPropagates() async {
        MockURLProtocol.handler = { _ in
            throw URLError(.cannotConnectToHost)
        }

        do {
            _ = try await makeClient().currentLocation()
            XCTFail("Expected an error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotConnectToHost)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
