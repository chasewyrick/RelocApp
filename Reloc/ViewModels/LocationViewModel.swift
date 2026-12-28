import Combine
import CoreLocation
import Foundation
import MapKit
import SwiftUI
import UIKit

@MainActor
final class LocationViewModel: ObservableObject {
    enum ConnectionState: Equatable {
        case idle
        case checking
        case online
        case offline(String)
    }

    struct AlertInfo {
        let title: String
        let message: String
    }

    struct StatusNote: Equatable {
        let text: String
        let isError: Bool
    }

    private enum Keys {
        static let serverAddress = "reloc.serverAddress"
        static let accuracy = "reloc.accuracy"
        static let randomRadius = "reloc.randomRadius"
        static let savedPlaces = "reloc.savedPlaces"
    }

    // MARK: - Persisted settings

    @Published var serverAddress: String {
        didSet {
            UserDefaults.standard.set(serverAddress, forKey: Keys.serverAddress)
            if oldValue != serverAddress {
                connectionState = .idle
                savedLocation = nil
                statusNote = nil
                autoSetupNote = nil
            }
        }
    }

    @Published var accuracy: Double {
        didSet { UserDefaults.standard.set(accuracy, forKey: Keys.accuracy) }
    }

    @Published var randomRadius: Double {
        didSet { UserDefaults.standard.set(randomRadius, forKey: Keys.randomRadius) }
    }

    // MARK: - Connection & actions

    @Published var connectionState: ConnectionState = .idle
    @Published var savedLocation: SavedLocation?
    @Published var alert: AlertInfo?
    @Published var isBusy = false
    @Published var statusNote: StatusNote?

    // MARK: - This iPhone / auto-setup

    @Published var deviceInfo: DeviceInfo?
    @Published var isAutoConfiguring = false
    @Published var autoSetupNote: String?

    // MARK: - Map selection

    @Published var selectedCoordinate: CLLocationCoordinate2D?
    @Published var isDraggingPin = false
    @Published var placeTitle = ""
    @Published var placeSubtitle = ""
    @Published var cameraPosition: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 24.0, longitude: 12.0),
        span: MKCoordinateSpan(latitudeDelta: 105.0, longitudeDelta: 105.0)
    ))

    // MARK: - Saved places

    @Published var savedPlaces: [SavedPlace] = []

    // MARK: - Search

    @Published var searchQuery = ""
    @Published var searchResults: [PlaceResult] = []
    @Published var searchMessage: String?
    @Published var isSearching = false

    private var hasPerformedInitialCheck = false
    private var searchTask: Task<Void, Never>?
    private var reverseGeocodeTask: Task<Void, Never>?

    init() {
        let environment = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        if environment["RELOC_RESET_STATE"] == "1" {
            // Automation hook: start each UI test run from a clean slate.
            defaults.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "com.chasewyrick.reloc")
        }

        let overrideAddress = (environment["RELOC_SERVER_ADDRESS"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        serverAddress = !overrideAddress.isEmpty
            ? overrideAddress
            : (defaults.string(forKey: Keys.serverAddress) ?? AppConfig.defaultServerAddress)

        let storedAccuracy = defaults.double(forKey: Keys.accuracy)
        accuracy = storedAccuracy > 0 ? min(200, max(5, storedAccuracy)) : 25

        let storedRadius = defaults.double(forKey: Keys.randomRadius)
        randomRadius = min(1000, max(0, storedRadius))

        if let data = defaults.data(forKey: Keys.savedPlaces),
           let storedPlaces = try? JSONDecoder().decode([SavedPlace].self, from: data) {
            savedPlaces = storedPlaces
        }
    }

    // MARK: - Lifecycle

    func onAppear() async {
        refreshDeviceInfo()
        guard !hasPerformedInitialCheck else { return }
        hasPerformedInitialCheck = true
        // Configure automatically on every launch; no setup taps needed.
        await autoConfigure()
    }

    /// True when a previous attempt failed and the app should retry by itself
    /// (for example after the user returns from changing the Wi-Fi proxy).
    var shouldAutoReconnect: Bool {
        if case .offline = connectionState { return true }
        return false
    }

    // MARK: - Device details & auto-setup

    func refreshDeviceInfo() {
        deviceInfo = DeviceInspector.inspect()
    }

    /// Reads this iPhone's model, iOS version and network, picks the server
    /// address that matches how the phone reaches the PC, connects, and saves
    /// the working address.
    func autoConfigure() async {
        guard !isAutoConfiguring else { return }
        isAutoConfiguring = true
        let startingAddress = serverAddress
        autoSetupNote = nil
        statusNote = nil
        connectionState = .checking
        defer { isAutoConfiguring = false }

        let info = DeviceInspector.inspect()
        deviceInfo = info

        // Try the address currently in the field first (so a manual choice is
        // kept), then the candidates ordered for this iPhone's network.
        var candidates: [String] = []
        let currentAddress = startingAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !currentAddress.isEmpty {
            candidates.append(currentAddress)
        }
        for address in DeviceInspector.orderedServerAddresses(for: info) where !candidates.contains(address) {
            candidates.append(address)
        }

        var connected: (address: String, current: SavedLocation?)?
        for address in candidates {
            // Stop probing if the user started editing the address by hand.
            guard serverAddress == startingAddress else { return }
            guard let baseURL = RelocClient.baseURL(from: address) else { continue }
            do {
                let current = try await RelocClient(baseURL: baseURL).currentLocation()
                connected = (address: address, current: current)
                break
            } catch {
                continue
            }
        }

        // Never overwrite an address the user typed while auto-configure was running.
        guard serverAddress == startingAddress else { return }

        if let connected = connected {
            serverAddress = connected.address
            applyConnection(connected.current)
            autoSetupNote = "Configured automatically — connected to \(connected.address)."
        } else {
            let best = DeviceInspector.preferredServerAddress(for: info)
            serverAddress = best
            connectionState = .offline("Auto-configure couldn't reach the Reloc server. Start Reloc Server on your PC and make sure the iPhone is on the same Wi-Fi network.")
            savedLocation = nil
            autoSetupNote = "No server answered. Saved the best address for this network: \(best)."
        }
        deviceInfo = DeviceInspector.inspect()
    }

    // MARK: - Server connection

    func checkConnection() async {
        guard let baseURL = RelocClient.baseURL(from: serverAddress) else {
            connectionState = .offline("Enter the server address shown in the Reloc server window.")
            return
        }
        if isAutoConfiguring { return }
        if case .checking = connectionState { return }
        connectionState = .checking
        statusNote = nil
        do {
            // action=query is answered both directly on the UI port and through
            // the proxy port, so it doubles as a reachability check.
            let current = try await RelocClient(baseURL: baseURL).currentLocation()
            // Ignore a late reply if the server address changed while connecting.
            guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
            applyConnection(current)
        } catch {
            // A network error on the default address may simply mean this iPhone
            // reaches the PC through a different interface (Wi-Fi vs Ethernet vs
            // Tailscale). Try the other preconfigured addresses before giving up.
            if error is URLError, let fallback = await reachableFallback(excluding: baseURL) {
                guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
                serverAddress = fallback.address
                applyConnection(fallback.current)
                statusNote = StatusNote(
                    text: "Connected via \(fallback.address). This address is now saved for next time.",
                    isError: false
                )
                return
            }
            guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
            connectionState = .offline(Self.friendlyMessage(for: error))
        }
    }

    private func applyConnection(_ current: SavedLocation?) {
        connectionState = .online
        savedLocation = current
        if let current = current {
            showSavedLocationOnMap(current)
        }
    }

    private func reachableFallback(excluding baseURL: URL) async -> (address: String, current: SavedLocation?)? {
        let info = deviceInfo ?? DeviceInspector.inspect()
        for address in DeviceInspector.orderedServerAddresses(for: info) {
            guard let candidate = RelocClient.baseURL(from: address), candidate != baseURL else { continue }
            do {
                let current = try await RelocClient(baseURL: candidate).currentLocation()
                return (address: address, current: current)
            } catch {
                continue
            }
        }
        return nil
    }

    // MARK: - Search

    func performSearch() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            searchResults = []
            searchMessage = "Enter at least two characters to search."
            return
        }
        searchTask?.cancel()
        isSearching = true
        searchMessage = nil
        searchResults = []
        statusNote = nil

        if let coordinate = Self.parseCoordinate(query) {
            searchResults = [PlaceResult(title: "Coordinates", subtitle: coordinate.relocText, coordinate: coordinate)]
            isSearching = false
            return
        }

        searchTask = Task { [weak self] in
            let results = await PlaceSearchService.search(query)
            guard !Task.isCancelled, let self = self else { return }
            self.searchResults = results
            self.searchMessage = results.isEmpty ? "No places found. Try adding a city or country." : nil
            self.isSearching = false
        }
    }

    func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchResults = []
        searchMessage = nil
        isSearching = false
    }

    func choose(_ place: PlaceResult) {
        presentPlace(place, updateSearchField: true)
    }

    private func presentPlace(_ place: PlaceResult, updateSearchField: Bool) {
        searchResults = []
        searchMessage = nil
        if updateSearchField {
            // Keep typed coordinates visible for a "lat, lon" lookup.
            searchQuery = place.subtitle == place.coordinate.relocText ? place.subtitle : place.title
        }
        reverseGeocodeTask?.cancel()
        selectedCoordinate = place.coordinate
        placeTitle = place.title
        placeSubtitle = place.subtitle
        statusNote = nil
        moveCamera(to: place.coordinate, span: 0.08)
    }

    // MARK: - Map

    func dropPin(at coordinate: CLLocationCoordinate2D) {
        guard Self.isValid(coordinate) else { return }
        isDraggingPin = false
        searchResults = []
        searchMessage = nil
        reverseGeocodeTask?.cancel()
        selectedCoordinate = coordinate
        placeTitle = coordinate.relocText
        placeSubtitle = "Dropped pin"
        statusNote = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        reverseGeocode(coordinate)
    }

    /// Called once when a drag on the pin is recognised.
    func beginDraggingPin() {
        guard !isDraggingPin else { return }
        isDraggingPin = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        reverseGeocodeTask?.cancel()
        searchResults = []
        searchMessage = nil
        statusNote = nil
    }

    /// Called continuously while the pin is dragged across the map.
    func dragPin(to coordinate: CLLocationCoordinate2D) {
        guard Self.isValid(coordinate) else { return }
        if !isDraggingPin {
            beginDraggingPin()
        }
        selectedCoordinate = coordinate
        placeTitle = coordinate.relocText
        placeSubtitle = "Release to look up this spot"
    }

    /// Called when the finger lifts; looks up the address under the pin.
    func finishDraggingPin() {
        guard isDraggingPin else { return }
        isDraggingPin = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard let coordinate = selectedCoordinate else { return }
        placeTitle = coordinate.relocText
        placeSubtitle = "Dropped pin"
        reverseGeocode(coordinate)
    }

    /// Re-centers the map on the current pin.
    func recenterOnSelection() {
        guard let coordinate = selectedCoordinate else { return }
        moveCamera(to: coordinate, span: 0.08)
    }

    // MARK: - Saved places

    /// Bookmarks the current pin, optionally under a custom name.
    func saveCurrentPlace(named rawName: String) {
        guard let coordinate = selectedCoordinate else { return }
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = placeTitle.isEmpty ? coordinate.relocText : placeTitle
        let place = SavedPlace(
            id: UUID(),
            name: trimmed.isEmpty ? fallbackName : trimmed,
            subtitle: placeSubtitle,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        // Saving the same spot again refreshes that bookmark instead of duplicating it.
        savedPlaces.removeAll { sameCoordinate($0.coordinate, coordinate) }
        savedPlaces.insert(place, at: 0)
        persistSavedPlaces()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        statusNote = StatusNote(text: "Saved to your places. Tap it any time to reuse it.", isError: false)
    }

    func openSavedPlace(_ place: SavedPlace) {
        presentPlace(place.placeResult, updateSearchField: false)
    }

    func removeSavedPlace(_ place: SavedPlace) {
        savedPlaces.removeAll { $0.id == place.id }
        persistSavedPlaces()
    }

    private func persistSavedPlaces() {
        if let data = try? JSONEncoder().encode(savedPlaces) {
            UserDefaults.standard.set(data, forKey: Keys.savedPlaces)
        }
    }

    private static let placeholderSubtitles: Set<String> = [
        "", "Dropped pin", "Release to look up this spot", "Active location on the server"
    ]

    private func sameCoordinate(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        abs(a.latitude - b.latitude) < 0.0000001 && abs(a.longitude - b.longitude) < 0.0000001
    }

    /// Replaces "Dropped pin"-style placeholder text on bookmarks once the real
    /// address for that spot has been looked up.
    private func refreshSavedPlaceSubtitles(for coordinate: CLLocationCoordinate2D, subtitle: String) {
        let resolved = subtitle.isEmpty ? coordinate.relocText : subtitle
        var changed = false
        for index in savedPlaces.indices
        where sameCoordinate(savedPlaces[index].coordinate, coordinate)
            && Self.placeholderSubtitles.contains(savedPlaces[index].subtitle) {
            savedPlaces[index].subtitle = resolved
            changed = true
        }
        if changed {
            persistSavedPlaces()
        }
    }

    private func showSavedLocationOnMap(_ saved: SavedLocation) {
        // Snap server values to the slider steps so the thumbs never sit off-step.
        accuracy = min(200, max(5, (Double(saved.accuracy) / 5).rounded() * 5))
        randomRadius = min(1000, max(0, (saved.randomRadius / 25).rounded() * 25))
        reverseGeocodeTask?.cancel()
        selectedCoordinate = saved.coordinate
        placeTitle = saved.coordinateText
        placeSubtitle = "Active location on the server"
        moveCamera(to: saved.coordinate, span: 0.08)
        reverseGeocode(saved.coordinate)
    }

    private func moveCamera(to coordinate: CLLocationCoordinate2D, span: Double) {
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
            ))
        }
    }

    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) {
        reverseGeocodeTask?.cancel()
        reverseGeocodeTask = Task { [weak self] in
            let result = await PlaceSearchService.reverse(coordinate)
            guard let place = result else { return }
            guard !Task.isCancelled, let self = self else { return }
            guard let current = self.selectedCoordinate,
                  abs(current.latitude - coordinate.latitude) < 0.000001,
                  abs(current.longitude - coordinate.longitude) < 0.000001 else { return }
            self.placeTitle = place.title
            self.placeSubtitle = place.subtitle
            self.refreshSavedPlaceSubtitles(for: coordinate, subtitle: place.subtitle)
        }
    }

    // MARK: - Set / restore location

    func setLocation() {
        guard !isBusy else { return }
        guard let coordinate = selectedCoordinate else {
            alert = AlertInfo(
                title: "Pick a location first",
                message: "Search for an address or tap the map to choose where you want to appear."
            )
            return
        }
        guard let baseURL = RelocClient.baseURL(from: serverAddress) else {
            alert = AlertInfo(
                title: "Server address needed",
                message: "Enter the address shown in the Reloc server window, for example 192.168.1.50:8464."
            )
            return
        }

        let accuracyValue = max(1, Int(accuracy.rounded()))
        let radiusValue = max(0, randomRadius)
        isBusy = true
        statusNote = nil

        Task {
            defer { isBusy = false }
            do {
                let saved = try await RelocClient(baseURL: baseURL).setLocation(
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude,
                    accuracy: accuracyValue,
                    randomRadius: radiusValue
                )
                // Ignore a reply for an address the user has since replaced.
                guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
                savedLocation = saved
                connectionState = .online
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                statusNote = StatusNote(
                    text: "Location set on the server. Tap Refresh Location on your iPhone to apply it.",
                    isError: false
                )
            } catch {
                guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                if error is URLError {
                    connectionState = .offline(Self.friendlyMessage(for: error))
                }
                alert = AlertInfo(title: "Couldn't set location", message: Self.friendlyMessage(for: error))
            }
        }
    }

    func restoreRealLocation() {
        guard !isBusy else { return }
        guard let baseURL = RelocClient.baseURL(from: serverAddress) else {
            alert = AlertInfo(
                title: "Server address needed",
                message: "Enter the address shown in the Reloc server window, for example 192.168.1.50:8464."
            )
            return
        }
        isBusy = true
        statusNote = nil

        Task {
            defer { isBusy = false }
            do {
                try await RelocClient(baseURL: baseURL).clearLocation()
                guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
                savedLocation = nil
                connectionState = .online
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                statusNote = StatusNote(
                    text: "Spoofing stopped. The server is passing through your real location again.",
                    isError: false
                )
            } catch {
                guard RelocClient.baseURL(from: serverAddress) == baseURL else { return }
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                if error is URLError {
                    connectionState = .offline(Self.friendlyMessage(for: error))
                }
                alert = AlertInfo(title: "Couldn't restore location", message: Self.friendlyMessage(for: error))
            }
        }
    }

    // MARK: - Helpers

    private static func isValid(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude.isFinite && coordinate.longitude.isFinite
            && (-90.0...90.0).contains(coordinate.latitude)
            && (-180.0...180.0).contains(coordinate.longitude)
    }

    /// Accepts "lat, lon" typed directly into the search field.
    static func parseCoordinate(_ text: String) -> CLLocationCoordinate2D? {
        let parts = text
            .replacingOccurrences(of: ";", with: ",")
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map { String($0) }
        guard parts.count == 2,
              let latitude = Double(parts[0]),
              let longitude = Double(parts[1]),
              (-90.0...90.0).contains(latitude),
              (-180.0...180.0).contains(longitude) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private static func friendlyMessage(for error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .networkConnectionLost:
                return "Can't reach the server. Check that Reloc Server is running, the iPhone is on the same Wi-Fi, and Local Network is allowed for Reloc (Settings → Privacy & Security → Local Network)."
            case .timedOut:
                return "The server didn't respond. Check that you're on the same Wi-Fi as the server and that its address hasn't changed."
            case .notConnectedToInternet:
                return "This iPhone appears to be offline."
            case .appTransportSecurityRequiresSecureConnection:
                return "iOS blocked a non-secure connection to the server."
            default:
                return urlError.localizedDescription
            }
        }
        if let clientError = error as? RelocClientError, let description = clientError.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
