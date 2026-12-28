import Foundation

enum RelocClientError: LocalizedError {
    case invalidServerAddress
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidServerAddress:
            return "Enter a valid server address, for example 192.168.1.50:8464."
        case .invalidResponse:
            return "The server sent an unexpected response. Make sure the address points to the Reloc server."
        case .server(let message):
            return message
        }
    }
}

/// Thin HTTP client for the Reloc server's settings API:
///   GET /reloc-settings/save?action=query
///   GET /reloc-settings/save?lon=..&lat=..&acc=..&randomRadius=..
///   GET /reloc-settings/save?action=clear
struct RelocClient {
    let baseURL: URL
    private let session: URLSession

    /// One shared, uncached session for every server call.
    static let sharedSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 7
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    init(baseURL: URL, session: URLSession = RelocClient.sharedSession) {
        self.baseURL = baseURL
        self.session = session
    }

    /// Accepts "192.168.1.50", "192.168.1.50:8464" or a full http:// URL.
    /// When no port is given the UI/API port 8464 is assumed.
    static func baseURL(from input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: " ", with: "")
        if !text.contains("://") {
            text = "http://" + text
        }
        guard var components = URLComponents(string: text),
              let host = components.host, !host.isEmpty,
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        if components.port == nil {
            components.port = 8464
        }
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Returns the location currently stored on the server, or nil when none is set.
    func currentLocation() async throws -> SavedLocation? {
        let response = try await send(action: "query")
        if response.success {
            return response.savedLocation
        }
        // success == false with the "nothing saved" error is a normal empty state.
        return nil
    }

    func setLocation(latitude: Double, longitude: Double, accuracy: Int, randomRadius: Double) async throws -> SavedLocation {
        let response = try await send(action: nil, extraItems: [
            URLQueryItem(name: "lon", value: Self.numberString(longitude)),
            URLQueryItem(name: "lat", value: Self.numberString(latitude)),
            URLQueryItem(name: "acc", value: String(max(1, accuracy))),
            URLQueryItem(name: "randomRadius", value: Self.numberString(max(0, randomRadius)))
        ])
        guard response.success, let saved = response.savedLocation else {
            throw RelocClientError.server(response.error ?? "The server could not set this location.")
        }
        return saved
    }

    func clearLocation() async throws {
        let response = try await send(action: "clear")
        guard response.success else {
            throw RelocClientError.server(response.error ?? "The server could not clear the location.")
        }
    }

    // MARK: - Transport

    private func send(action: String?, extraItems: [URLQueryItem] = []) async throws -> RelocResponse {
        var url = baseURL
            .appendingPathComponent("reloc-settings")
            .appendingPathComponent("save")
        var items = extraItems
        if let action = action {
            items.append(URLQueryItem(name: "action", value: action))
        }
        if !items.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = items
            if let composed = components.url {
                url = composed
            }
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw RelocClientError.invalidResponse
        }
        do {
            return try JSONDecoder().decode(RelocResponse.self, from: data)
        } catch {
            throw RelocClientError.invalidResponse
        }
    }

    private static func numberString(_ value: Double) -> String {
        String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

/// Shape of every JSON answer from /reloc-settings/save.
private struct RelocResponse: Decodable {
    let success: Bool
    let longitude: Double?
    let latitude: Double?
    let accuracy: Int?
    let randomRadius: Double?
    let updatedAt: String?
    let error: String?

    var savedLocation: SavedLocation? {
        guard let latitude = latitude, let longitude = longitude else { return nil }
        return SavedLocation(
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy ?? 25,
            randomRadius: randomRadius ?? 0,
            updatedAt: updatedAt
        )
    }
}
