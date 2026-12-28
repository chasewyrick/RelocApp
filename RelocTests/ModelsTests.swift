import CoreLocation
import XCTest
@testable import Reloc

final class ModelsTests: XCTestCase {
    func testSavedPlaceCodableRoundTrip() throws {
        let place = SavedPlace(
            id: UUID(),
            name: "Home",
            subtitle: "1 Main St",
            latitude: 48.8566,
            longitude: 2.3522
        )
        let data = try JSONEncoder().encode([place])
        let decoded = try JSONDecoder().decode([SavedPlace].self, from: data)

        XCTAssertEqual(decoded, [place])
        XCTAssertEqual(decoded.first?.coordinate.latitude ?? 0, 48.8566, accuracy: 0.000001)
        XCTAssertEqual(decoded.first?.placeResult.title, "Home")
        XCTAssertEqual(decoded.first?.placeResult.subtitle, "1 Main St")
    }

    func testCoordinateTextFormattingIsLocaleIndependent() {
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        XCTAssertEqual(coordinate.relocText, "35.67620, 139.65030")

        let negative = CLLocationCoordinate2D(latitude: -33.8688, longitude: -151.2093)
        XCTAssertEqual(negative.relocText, "-33.86880, -151.20930")
    }

    func testSavedLocationSummaryText() {
        let full = SavedLocation(latitude: 40.758, longitude: -73.9857, accuracy: 30, randomRadius: 50, updatedAt: nil)
        XCTAssertEqual(full.coordinateText, "40.75800, -73.98570")
        XCTAssertEqual(full.summaryText, "40.75800, -73.98570 · accuracy 30 m · ±50 m")

        let plain = SavedLocation(latitude: 1, longitude: 2, accuracy: 25, randomRadius: 0, updatedAt: nil)
        XCTAssertEqual(plain.summaryText, "1.00000, 2.00000 · accuracy 25 m")
    }
}

@MainActor
final class CoordinateParsingTests: XCTestCase {
    func testCommaSeparatedCoordinates() {
        let coordinate = LocationViewModel.parseCoordinate("48.8566, 2.3522")
        XCTAssertEqual(coordinate?.latitude ?? 0, 48.8566, accuracy: 0.000001)
        XCTAssertEqual(coordinate?.longitude ?? 0, 2.3522, accuracy: 0.000001)
    }

    func testSpaceAndSemicolonSeparators() {
        let space = LocationViewModel.parseCoordinate("48.8566 2.3522")
        XCTAssertEqual(space?.latitude ?? 0, 48.8566, accuracy: 0.000001)

        let semicolon = LocationViewModel.parseCoordinate("48.8566;2.3522")
        XCTAssertEqual(semicolon?.longitude ?? 0, 2.3522, accuracy: 0.000001)
    }

    func testNegativeCoordinatesAndBounds() {
        let negative = LocationViewModel.parseCoordinate("-33.8688, -151.2093")
        XCTAssertEqual(negative?.latitude ?? 0, -33.8688, accuracy: 0.000001)
        XCTAssertEqual(negative?.longitude ?? 0, -151.2093, accuracy: 0.000001)

        XCTAssertNotNil(LocationViewModel.parseCoordinate("90, 180"))
        XCTAssertNotNil(LocationViewModel.parseCoordinate("-90, -180"))
    }

    func testInvalidCoordinateInputs() {
        XCTAssertNil(LocationViewModel.parseCoordinate("48.8566"))
        XCTAssertNil(LocationViewModel.parseCoordinate("95, 10"))
        XCTAssertNil(LocationViewModel.parseCoordinate("10, 190"))
        XCTAssertNil(LocationViewModel.parseCoordinate("Paris, France"))
        XCTAssertNil(LocationViewModel.parseCoordinate("1, 2, 3"))
        XCTAssertNil(LocationViewModel.parseCoordinate(""))
    }
}
