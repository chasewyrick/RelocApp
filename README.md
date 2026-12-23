# Reloc for iOS

A small, native SwiftUI companion app for [Reloc2](https://github.com/chasewyrick/Reloc2). Type an address, confirm the pin on the map, tap **Set Location** — and the Reloc server starts reporting that position to your iPhone.

> **Important:** an iPhone app cannot change the device's system location by itself. Reloc works by running the **Reloc2 server** on a computer, which rewrites Apple's network-location responses while your iPhone uses it as a Wi‑Fi proxy. This app is the remote control for that server. Without the server running, the Wi‑Fi proxy configured, and an iOS version that Reloc2 supports, nothing changes on the phone.

## What it does

- Search any address or place worldwide, type `lat, lon` directly, or tap the map to drop a pin
- Polished, system-native interface (light and dark mode, iPhone, iOS 17+)
- Accuracy and random-offset controls that map to the server's `acc` and `randomRadius` parameters
- **Set Location**, **Restore Real Location**, and a live "Live on the server" card showing what the server is currently reporting
- Built-in setup guide covering the proxy, the location refresh trick, and cleanup
- Remembers the server address and tuning values between launches

## Requirements

| | |
|---|---|
| Building | Xcode 16 or newer on macOS — or the free GitHub Actions workflow included here |
| Running the app | iOS / iPadOS 17.0 or newer |
| Actually spoofing | Reloc2 server on the same network, manual Wi‑Fi proxy on the iPhone, and an iOS version unaffected by CVE‑2026‑114015 (see the Reloc2 README for the current list) |

## Getting the IPA

### Download the prebuilt IPA

The latest build is attached to the [v1.0.0 release](https://github.com/chasewyrick/RelocApp/releases/latest):

- Direct download: [`Reloc-unsigned.ipa`](https://github.com/chasewyrick/RelocApp/releases/download/v1.0.0/Reloc-unsigned.ipa) (422,888 bytes)
- SHA-256: `40d6be8d26ca6bbbcea0f0683071ff343aad1216f4f8e8aa14c7d4751aa23187`
- Or open the repository → **Releases** → **Reloc 1.0.0 - unsigned IPA** → download `Reloc-unsigned.ipa`.

The IPA is **unsigned** so it can be built without an Apple Developer account. It has to be signed before iOS will install it (see below).

### Option A — Rebuild with GitHub Actions (no Mac needed)

The workflow in `.github/workflows/build-ipa.yml` builds an unsigned `Reloc-unsigned.ipa` on a macOS runner on every push to `main`, or on demand:

1. Open the repository on GitHub → **Actions** → **Build IPA** → **Run workflow**.
2. Open the finished run and download the **Reloc-unsigned-ipa** artifact from the **Artifacts** section.
3. Unzip the download — inside is `Reloc-unsigned.ipa`.

To build from a copy of this project in another repository, push it to `main` and the same workflow runs there.

### Option B — Build on a Mac

```bash
open Reloc.xcodeproj   # press Run, or set your signing team and archive
```

or, for an unsigned IPA:

```bash
bash scripts/make_ipa.sh   # writes build/Reloc-unsigned.ipa
```

### Installing on your iPhone

Sign and install `Reloc-unsigned.ipa` with a sideloading tool such as **Sideloadly**, **AltStore**, or **ESign**, using your own Apple ID. A free Apple ID works because the app uses no special entitlements; the install simply expires after 7 days and needs to be refreshed. A paid developer account extends that to a year.

## Using it

1. **Start the server.** Follow the [Reloc2 README](https://github.com/chasewyrick/Reloc2): build it with Go (`go build -o reloc-revived .`) and run it on a computer connected to the same Wi‑Fi as the iPhone. The terminal prints the computer's IP address and the ports.
2. **Configure the Wi‑Fi proxy on the iPhone.** Settings → Wi‑Fi → ⓘ next to your network → Configure Proxy → Manual:
   - Server: your computer's IP address
   - Port: `8463`
   - Authentication: off

   Turn off VPN and iCloud Private Relay while using Reloc.
3. **Connect the app.** Open Reloc, enter `<computer-ip>:8464` in the server field, and tap **Connect**. A green "Server connected" means the app reached Reloc. (If the server already has a location saved, it appears on the map.)
4. **Pick a place.** Search for an address and choose a result, type `lat, lon`, or tap the map. Adjust **Accuracy** and **Random offset** if you want, then tap **Set Location**.
5. **Refresh location on the iPhone.** Turn Location Services off → turn Airplane Mode on (make sure Wi‑Fi and Bluetooth are off) → wait about 10 seconds → turn Airplane Mode off → wait for the proxy to reconnect → turn Location Services back on. The new position is picked up by apps that use network location.
6. **When finished.** Tap **Restore Real Location** in the app, and set Configure Proxy back to **Off** in Wi‑Fi settings.

The same steps are available inside the app from the **?** button.

## How it talks to Reloc2

The app uses the server's existing settings API, which answers both directly on the UI port (`:8464`) and through the proxy port (`:8463`):

| App action | Request |
|---|---|
| Connect / refresh state | `GET /reloc-settings/save?action=query` |
| Set Location | `GET /reloc-settings/save?lon=<lon>&lat=<lat>&acc=<m>&randomRadius=<m>` |
| Restore Real Location | `GET /reloc-settings/save?action=clear` |

`action=query` is used for the connection check rather than `/healthz`, because the proxy port does not serve `/healthz` but does serve the settings endpoint.

Address search and reverse geocoding use OpenStreetMap's Nominatim (matching Reloc2's own web page), falling back to Apple's `CLGeocoder`; the map is Apple Maps.

## Project layout

```
RelocApp/
├── Config/Info.plist              # iOS 17+, ATS for local HTTP, local-network usage text
├── Reloc/
│   ├── RelocApp.swift             # @main entry point
│   ├── Models/Models.swift        # SavedLocation, PlaceResult, coordinate formatting
│   ├── Services/
│   │   ├── RelocClient.swift      # HTTP client + server address parsing
│   │   └── PlaceSearchService.swift # Nominatim + CLGeocoder search / reverse geocoding
│   ├── ViewModels/LocationViewModel.swift
│   ├── Views/
│   │   ├── ContentView.swift      # main screen
│   │   ├── SetupGuideView.swift   # in-app instructions
│   │   └── ViewStyling.swift      # card style
│   └── Assets.xcassets            # app icon + accent color
├── Reloc.xcodeproj                # Xcode 16 project (synchronized folders)
├── scripts/
│   ├── make_ipa.sh                # build unsigned IPA on macOS
│   └── generate_icon.py           # regenerates AppIcon.png (Pillow)
└── .github/workflows/build-ipa.yml
```

## Notes and limitations

- **Network location only.** Reloc2 rewrites Wi‑Fi and cellular positioning responses, not GPS hardware. Indoors it usually sticks; outdoors with a strong GPS fix the phone can still show its real position.
- **iOS version dependent.** Reloc2 relies on a certificate-validation bug; patched versions reject the connection. Per the Reloc2 README the fix landed in iOS/iPadOS 27.3.1, 18.7.13 and 17.7.12, so use it only on versions that are still affected.
- **Geocoding needs internet.** Nominatim is a free public service with fair-use limits; it is only called when you search or drop a pin.
- **No server authentication.** Keep the Reloc server on a trusted Wi‑Fi network or behind a private VPN such as Tailscale.
- **Bundle ID.** The project uses `com.chasewyrick.reloc`. Change it in the target's build settings if your signing tool asks for a unique identifier.
- **Xcode 16+ is required to open the project** because it uses synchronized folders; new Swift files placed under `Reloc/` are picked up automatically.
- Use Reloc only on devices and networks you own or are explicitly authorized to use.
