import CoreLocation
import Foundation
import MapKit
import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = LocationViewModel()
    @State private var showGuide = false
    @State private var showRefreshGuide = false
    @State private var showSavePrompt = false
    @State private var saveNameDraft = ""
    @State private var mapInteractionModes: MapInteractionModes = .all

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    deviceCard
                    serverCard
                    searchCard
                    mapCard
                    selectionSummary
                    if !model.savedPlaces.isEmpty {
                        savedPlacesCard
                    }
                    tuningCard
                    actionCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Reloc")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showGuide = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.title3)
                    }
                    .accessibilityLabel("Setup guide")
                }
            }
            .sheet(isPresented: $showGuide) {
                SetupGuideView()
            }
            .sheet(isPresented: $showRefreshGuide) {
                RefreshGuideView()
            }
            .alert(
                model.alert?.title ?? "Notice",
                isPresented: Binding(
                    get: { model.alert != nil },
                    set: { isPresented in
                        if !isPresented { model.alert = nil }
                    }
                )
            ) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(model.alert?.message ?? "")
            }
            .task {
                await model.onAppear()
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else {
                    // If the app is interrupted mid-drag, never leave the map frozen.
                    if model.isDraggingPin {
                        mapInteractionModes = .all
                        model.finishDraggingPin()
                    }
                    return
                }
                model.refreshDeviceInfo()
                if model.shouldAutoReconnect {
                    Task { await model.autoConfigure() }
                }
            }
        }
    }

    // MARK: - This iPhone / auto-setup

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: "iphone.gen3")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.deviceInfo?.modelName ?? "This iPhone")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityIdentifier("deviceModelName")
                    Text(deviceSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if let info = model.deviceInfo {
                    compatibilityBadge(info.compatibility)
                        .fixedSize()
                }
            }

            if let info = model.deviceInfo {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    let preferred = DeviceInspector.preferredServerAddress(for: info)
                    deviceRow(
                        icon: "server.rack",
                        title: "Best server for this network",
                        value: preferred
                    )
                    deviceRow(
                        icon: "network",
                        title: "Wi-Fi proxy to enter on iPhone",
                        value: DeviceInspector.proxyAddress(forServerAddress: preferred)
                    )
                    proxyStatusRow(info, expected: DeviceInspector.proxyAddress(forServerAddress: preferred))
                }
                if info.compatibility == .patched {
                    warningText("iOS \(info.systemVersion) is patched. Reloc2's proxy is rejected on this version, so location spoofing will not work.")
                } else if info.localIP == nil && info.hasTailscale {
                    warningText("No Wi-Fi address detected. Join your Wi-Fi network for the proxy setup, or use Tailscale.")
                }
            }

            Button {
                Task { await model.autoConfigure() }
            } label: {
                HStack(spacing: 8) {
                    if model.isAutoConfiguring {
                        ProgressView()
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(model.isAutoConfiguring ? "Auto-Configuring…" : "Auto-Configure This iPhone")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(model.isAutoConfiguring)
            .accessibilityIdentifier("autoConfigureButton")

            Text(model.autoSetupNote ?? "Runs automatically when the app opens: reads this iPhone's model, iOS version and network, picks the right server address, and connects.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("autoSetupNote")
        }
        .cardStyle()
    }

    private var deviceSubtitle: String {
        guard let info = model.deviceInfo else { return "Reading device details…" }
        return "iOS \(info.systemVersion) · \(info.networkText)"
    }

    private func compatibilityBadge(_ compatibility: OSCompatibility) -> some View {
        let style: (text: String, color: Color, icon: String)
        switch compatibility {
        case .compatible:
            style = ("Compatible", Color.green, "checkmark.circle.fill")
        case .patched:
            style = ("Not supported", Color.red, "xmark.octagon.fill")
        case .unknown:
            style = ("Unverified", Color.orange, "questionmark.circle.fill")
        }
        return HStack(spacing: 4) {
            Image(systemName: style.icon)
            Text(style.text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(style.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(style.color.opacity(0.12), in: Capsule())
    }

    private func deviceRow(icon: String, title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.trailing)
                .layoutPriority(1)
        }
    }

    private func proxyStatusRow(_ info: DeviceInfo, expected: String) -> some View {
        let detected = info.systemProxy
        let matches = detected == expected
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: matches ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(matches ? Color.green : Color.orange)
                .frame(width: 16)
            Text("Wi-Fi proxy detected on iPhone")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(proxyDetectionText(detected: detected, expected: expected))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(matches ? Color.green : Color.primary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
        }
    }

    private func proxyDetectionText(detected: String?, expected: String) -> String {
        guard let detected = detected else { return "Not detected" }
        if detected == expected { return "\(detected) · correct" }
        return "\(detected) · expected \(expected)"
    }

    private func warningText(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.orange)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.orange.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Server

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("serverStatusTitle")
                    Text(statusDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button {
                    Task { await model.checkConnection() }
                } label: {
                    if isChecking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Connect", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isChecking || trimmedAddress.isEmpty)
                .accessibilityIdentifier("connectButton")
            }

            Divider()

            HStack(spacing: 8) {
                Image(systemName: "server.rack")
                    .foregroundStyle(.secondary)
                TextField("Server address, e.g. 192.168.1.50:8464", text: $model.serverAddress)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .accessibilityIdentifier("serverAddressField")
                    .onSubmit {
                        Task { await model.checkConnection() }
                    }
            }
            .font(.subheadline)
        }
        .cardStyle()
    }

    // MARK: - Search

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search an address or place", text: $model.searchQuery)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .accessibilityIdentifier("searchField")
                        .onSubmit { model.performSearch() }
                    if !model.searchQuery.isEmpty {
                        Button {
                            model.clearSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 48)
                .background(Color(uiColor: .tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    model.performSearch()
                } label: {
                    Group {
                        if model.isSearching {
                            ProgressView()
                        } else {
                            Text("Search")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.isSearching || searchableQuery.count < 2)
                .accessibilityIdentifier("searchButton")
            }

            if let message = model.searchMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !model.searchResults.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(model.searchResults.enumerated()), id: \.element.id) { index, place in
                        Button {
                            model.choose(place)
                        } label: {
                            placeRow(place)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("searchResult_\(index)")
                        if place.id != model.searchResults.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
        .cardStyle()
    }

    private func placeRow(_ place: PlaceResult) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "mappin.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(place.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Map

    private var mapCard: some View {
        MapReader { proxy in
            Map(position: $model.cameraPosition, interactionModes: mapInteractionModes) {
                if let coordinate = model.selectedCoordinate {
                    Annotation("Selected location", coordinate: coordinate) {
                        pinView
                    }
                }
            }
            .accessibilityIdentifier("pinMap")
            .onTapGesture { screenPoint in
                // Tapping the pin itself should not reset its address.
                if let selected = model.selectedCoordinate,
                   let pinPoint = proxy.convert(selected, to: .local),
                   pinTouchRect(at: pinPoint).contains(screenPoint) {
                    return
                }
                if let coordinate = proxy.convert(screenPoint, from: .local) {
                    model.dropPin(at: coordinate)
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .local)
                    .onChanged { drag in
                        if !model.isDraggingPin {
                            guard let coordinate = model.selectedCoordinate,
                                  let pinPoint = proxy.convert(coordinate, to: .local),
                                  pinTouchRect(at: pinPoint).contains(drag.startLocation) else {
                                return
                            }
                            // Freeze the map so the drag moves only the pin.
                            mapInteractionModes = []
                            model.beginDraggingPin()
                        }
                        if let coordinate = proxy.convert(drag.location, from: .local) {
                            model.dragPin(to: coordinate)
                        }
                    }
                    .onEnded { _ in
                        if model.isDraggingPin {
                            mapInteractionModes = .all
                            model.finishDraggingPin()
                        }
                    }
            )
        }
        .frame(height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topLeading) {
            Label(mapHintText, systemImage: "hand.tap")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .padding(10)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            if let coordinate = model.selectedCoordinate {
                Text(coordinate.relocText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.selectedCoordinate != nil && !model.isDraggingPin {
                Button {
                    model.recenterOnSelection()
                } label: {
                    Image(systemName: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 38, height: 38)
                        .background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(10)
                .accessibilityLabel("Center map on pin")
            }
        }
        .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 2)
    }

    private var pinView: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(model.isDraggingPin ? 0.30 : 0.22))
                .frame(width: model.isDraggingPin ? 58 : 46, height: model.isDraggingPin ? 58 : 46)
            Circle()
                .fill(Color.accentColor)
                .frame(width: model.isDraggingPin ? 26 : 22, height: model.isDraggingPin ? 26 : 22)
                .overlay(Circle().stroke(Color.white, lineWidth: 3))
                .shadow(color: Color.black.opacity(0.25), radius: 3, x: 0, y: 1)
        }
        .frame(width: 64, height: 64)
        .animation(.easeInOut(duration: 0.15), value: model.isDraggingPin)
    }

    private func pinTouchRect(at point: CGPoint) -> CGRect {
        CGRect(x: point.x - 36, y: point.y - 36, width: 72, height: 72)
    }

    private var mapHintText: String {
        if model.isDraggingPin { return "Release to set this spot" }
        if model.selectedCoordinate == nil { return "Tap the map to drop a pin" }
        return "Drag the pin to fine-tune"
    }

    // MARK: - Selection summary

    private var selectionSummary: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: model.selectedCoordinate == nil ? "mappin.slash" : "mappin.and.ellipse")
                .font(.title3)
                .foregroundStyle(model.selectedCoordinate == nil ? Color.secondary : Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.selectedCoordinate == nil ? "No location selected" : model.placeTitle)
                    .font(.headline)
                    .lineLimit(2)
                    .accessibilityIdentifier("placeTitle")
                Text(model.selectedCoordinate == nil
                     ? "Search for an address above, or tap the map to drop a pin and drag it to fine-tune."
                     : model.placeSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("placeSubtitle")
                if let coordinate = model.selectedCoordinate {
                    Text(coordinate.relocText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("placeCoordinate")
                }
            }
            Spacer(minLength: 0)
            if model.selectedCoordinate != nil {
                Button {
                    if let existing = matchingSavedPlace {
                        saveNameDraft = existing.name
                    } else if let coordinate = model.selectedCoordinate, model.placeTitle != coordinate.relocText {
                        saveNameDraft = model.placeTitle
                    } else {
                        saveNameDraft = ""
                    }
                    showSavePrompt = true
                } label: {
                    Image(systemName: isCurrentPlaceSaved ? "bookmark.fill" : "bookmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 36, height: 36)
                        .background(Color.accentColor.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCurrentPlaceSaved ? "Saved place, tap to rename" : "Save this place")
                .accessibilityIdentifier("bookmarkButton")
            }
        }
        .cardStyle()
        .contextMenu {
            if let coordinate = model.selectedCoordinate {
                Button {
                    UIPasteboard.general.string = coordinate.relocText
                } label: {
                    Label("Copy Coordinates", systemImage: "doc.on.doc")
                }
            }
        }
        .alert("Save This Place", isPresented: $showSavePrompt) {
            TextField("Name (optional)", text: $saveNameDraft)
            Button("Save") {
                model.saveCurrentPlace(named: saveNameDraft)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Give this location a short name so you can jump back to it later. Leave it empty to use the current title.")
        }
    }

    // MARK: - Saved places

    private var savedPlacesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(Color.accentColor)
                Text("Saved Places")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("savedPlacesHeader")
                Spacer()
                Text("\(model.savedPlaces.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(model.savedPlaces) { place in
                    HStack(spacing: 8) {
                        Button {
                            model.openSavedPlace(place)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(place.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("savedPlaceRow")
                        Button(role: .destructive) {
                            model.removeSavedPlace(place)
                        } label: {
                            Image(systemName: "trash")
                                .font(.footnote)
                                .foregroundStyle(Color.secondary)
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(place.name)")
                        .accessibilityIdentifier("deleteSavedPlace")
                    }
                    if place.id != model.savedPlaces.last?.id {
                        Divider()
                    }
                }
            }
        }
        .cardStyle()
    }

    // MARK: - Tuning

    private var tuningCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Reported position")
                .font(.subheadline.weight(.semibold))

            sliderRow(
                title: "Accuracy",
                valueText: "\(Int(model.accuracy.rounded())) m",
                caption: "Lower means the phone reports a tighter, more confident fix.",
                value: $model.accuracy,
                range: 5...200,
                step: 5
            )

            Divider()

            sliderRow(
                title: "Random offset",
                valueText: model.randomRadius < 1 ? "Off" : "\(Int(model.randomRadius.rounded())) m",
                caption: "Each response jitters slightly within this radius. Off keeps the exact spot.",
                value: $model.randomRadius,
                range: 0...1000,
                step: 25
            )
        }
        .cardStyle()
    }

    private func sliderRow(
        title: String,
        valueText: String,
        caption: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(valueText)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.accentColor)
            }
            Slider(value: value, in: range, step: step)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Actions

    private var actionCard: some View {
        VStack(spacing: 14) {
            Button {
                model.setLocation()
            } label: {
                HStack(spacing: 8) {
                    if model.isBusy {
                        ProgressView()
                            .tint(Color.white)
                    } else {
                        Image(systemName: "location.fill")
                    }
                    Text("Set Location")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isBusy || model.selectedCoordinate == nil)
            .opacity(model.selectedCoordinate == nil ? 0.55 : 1)
            .accessibilityIdentifier("setLocationButton")

            if let saved = model.savedLocation {
                activeLocationView(saved)
            }

            if let note = model.statusNote {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: note.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(note.isError ? Color.red : Color.green)
                    Text(note.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("statusNote")
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background((note.isError ? Color.red : Color.green).opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                showRefreshGuide = true
            } label: {
                Label("Refresh Location on iPhone", systemImage: "airplane")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("refreshGuideButton")

            Button(role: .destructive) {
                model.restoreRealLocation()
            } label: {
                Label("Restore Real Location", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(model.isBusy || trimmedAddress.isEmpty || model.savedLocation == nil)
            .accessibilityIdentifier("restoreLocationButton")

            Text("After setting a location, tap Refresh Location on your iPhone. It walks through the Airplane Mode routine with a 10-second timer.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardStyle()
    }

    private func activeLocationView(_ saved: SavedLocation) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(Color.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Live on the server")
                    .font(.subheadline.weight(.semibold))
                Text(saved.summaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.green.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Derived state

    private var matchingSavedPlace: SavedPlace? {
        guard let coordinate = model.selectedCoordinate else { return nil }
        return model.savedPlaces.first { place in
            abs(place.latitude - coordinate.latitude) < 0.0000001
                && abs(place.longitude - coordinate.longitude) < 0.0000001
        }
    }

    private var isCurrentPlaceSaved: Bool {
        matchingSavedPlace != nil
    }

    private var trimmedAddress: String {
        model.serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchableQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isChecking: Bool {
        if case .checking = model.connectionState { return true }
        return false
    }

    private var statusColor: Color {
        switch model.connectionState {
        case .online:
            return .green
        case .checking:
            return .orange
        case .offline:
            return .red
        case .idle:
            return Color(uiColor: .systemGray3)
        }
    }

    private var statusTitle: String {
        switch model.connectionState {
        case .online:
            return "Server connected"
        case .checking:
            return "Connecting…"
        case .offline:
            return "Server not connected"
        case .idle:
            return trimmedAddress.isEmpty ? "Server not set" : "Not connected yet"
        }
    }

    private var statusDetail: String {
        switch model.connectionState {
        case .online:
            if let base = RelocClient.baseURL(from: model.serverAddress) {
                let port = base.port.map { ":\($0)" } ?? ""
                return "Ready · \((base.host ?? "") + port)"
            }
            return "Ready"
        case .checking:
            return "Contacting the Reloc server…"
        case .offline(let message):
            return message
        case .idle:
            if trimmedAddress.isEmpty {
                return "Enter the address shown in the Reloc server window."
            }
            return "Tap Connect to check the server."
        }
    }
}

#Preview {
    ContentView()
}
