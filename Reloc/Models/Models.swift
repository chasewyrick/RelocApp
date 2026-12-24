import CoreLocation
import Foundation

/// A location that the Reloc server is currently spoofing.
struct SavedLocation: Equatable {
    let latitude: Double
    let longitude: Double
    let accuracy: Int
    let randomRadius: Double
    let updatedAt: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var coordinateText: String {
        coordinate.relocText
    }

    var summaryText: String {
        var text = "\(coordinateText) · accuracy \(accuracy) m"
        if randomRadius > 0 {
            text += " · ±\(Int(randomRadius.rounded())) m"
        }
        return text
    }
}

/// A bookmarked location the user can jump back to later.
struct SavedPlace: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let subtitle: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var placeResult: PlaceResult {
        PlaceResult(title: name, subtitle: subtitle, coordinate: coordinate)
    }
}

/// One row in the address search results.
struct PlaceResult: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
}

extension CLLocationCoordinate2D {
    /// "35.67620, 139.65030" formatted with a stable decimal separator.
    var relocText: String {
        String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
    }
}
