import CoreLocation
import Foundation
import MapKit

/// Turns free-form addresses into coordinates and back.
///
/// Nominatim (OpenStreetMap) is tried first because it keeps working while
/// the Reloc proxy is active and does not depend on Apple's location stack.
/// Apple's CLGeocoder is used as a fallback for reliability.
enum PlaceSearchService {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = ["User-Agent": "Reloc/1.0 (iOS; com.chasewyrick.reloc)"]
        return URLSession(configuration: configuration)
    }()

    // MARK: - Public API

    static func search(_ query: String) async -> [PlaceResult] {
        if let results = await nominatimSearch(query) {
            return results
        }
        return await appleSearch(query)
    }

    static func reverse(_ coordinate: CLLocationCoordinate2D) async -> PlaceResult? {
        if let result = await nominatimReverse(coordinate) {
            return result
        }
        return await appleReverse(coordinate)
    }

    // MARK: - Nominatim (OpenStreetMap)

    private static func nominatimSearch(_ query: String) async -> [PlaceResult]? {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/search")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "limit", value: "6"),
            URLQueryItem(name: "q", value: query)
        ]
        guard let url = components?.url, let data = await fetch(url) else { return nil }
        guard let items = try? JSONDecoder().decode([NominatimSearchItem].self, from: data) else { return nil }

        return items.compactMap { item in
            guard let latitude = Double(item.lat), let longitude = Double(item.lon) else { return nil }
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            let title = displayTitle(name: item.name, displayName: item.displayName)
            return PlaceResult(title: title, subtitle: item.displayName, coordinate: coordinate)
        }
    }

    private static func nominatimReverse(_ coordinate: CLLocationCoordinate2D) async -> PlaceResult? {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/reverse")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "lat", value: Self.numberString(coordinate.latitude)),
            URLQueryItem(name: "lon", value: Self.numberString(coordinate.longitude)),
            URLQueryItem(name: "zoom", value: "12")
        ]
        guard let url = components?.url, let data = await fetch(url) else { return nil }
        guard let item = try? JSONDecoder().decode(NominatimReverseItem.self, from: data) else { return nil }
        let displayName = (item.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !displayName.isEmpty else { return nil }
        let title = displayTitle(name: item.name, displayName: displayName)
        return PlaceResult(title: title, subtitle: displayName, coordinate: coordinate)
    }

    // MARK: - Apple geocoder fallback

    private static func appleSearch(_ query: String) async -> [PlaceResult] {
        let geocoder = CLGeocoder()
        let placemarks = try? await geocoder.geocodeAddressString(query)
        guard let found = placemarks else { return [] }
        return found.compactMap { placemark in
            guard let coordinate = placemark.location?.coordinate else { return nil }
            let title = displayTitle(name: placemark.name, displayName: placemarkTitle(placemark))
            let subtitle = placemarkSubtitle(placemark)
            return PlaceResult(
                title: title,
                subtitle: subtitle.isEmpty ? coordinate.relocText : subtitle,
                coordinate: coordinate
            )
        }
    }

    private static func appleReverse(_ coordinate: CLLocationCoordinate2D) async -> PlaceResult? {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let placemarks = try? await geocoder.reverseGeocodeLocation(location)
        guard let placemark = placemarks?.first else { return nil }
        let title = displayTitle(name: placemark.locality, displayName: placemarkTitle(placemark))
        let subtitle = placemarkSubtitle(placemark)
        return PlaceResult(
            title: title,
            subtitle: subtitle.isEmpty ? coordinate.relocText : subtitle,
            coordinate: coordinate
        )
    }

    // MARK: - Helpers

    private static func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let result = try? await session.data(for: request) else { return nil }
        guard let response = result.1 as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            return nil
        }
        return result.0
    }

    private static func numberString(_ value: Double) -> String {
        String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func displayTitle(name: String?, displayName: String) -> String {
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedName.isEmpty { return trimmedName }
        let firstPart = displayName
            .components(separatedBy: ",")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return firstPart.isEmpty ? displayName : firstPart
    }

    private static func placemarkTitle(_ placemark: CLPlacemark) -> String {
        let candidates = [placemark.name, placemark.locality, placemark.administrativeArea, placemark.country]
        for candidate in candidates {
            if let value = candidate, !value.isEmpty {
                return value
            }
        }
        return "Location"
    }

    private static func placemarkSubtitle(_ placemark: CLPlacemark) -> String {
        let street = [placemark.subThoroughfare, placemark.thoroughfare]
            .compactMap { $0 }
            .joined(separator: " ")
        let candidates: [String?] = [
            street,
            placemark.locality,
            placemark.administrativeArea,
            placemark.postalCode,
            placemark.country
        ]
        var parts: [String] = []
        for candidate in candidates {
            guard let raw = candidate else { continue }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, !parts.contains(value) {
                parts.append(value)
            }
        }
        return parts.joined(separator: ", ")
    }
}

private struct NominatimSearchItem: Decodable {
    let lat: String
    let lon: String
    let name: String?
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case lat
        case lon
        case name
        case displayName = "display_name"
    }
}

private struct NominatimReverseItem: Decodable {
    let name: String?
    let displayName: String?

    enum CodingKeys: String, CodingKey {
        case name
        case displayName = "display_name"
    }
}
