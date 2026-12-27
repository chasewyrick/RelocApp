# Reloc for iOS

A small, native SwiftUI companion app for [Reloc2](https://github.com/chasewyrick/Reloc2). Type an address, confirm the pin on the map, tap **Set Location** — and the Reloc server starts reporting that position to your iPhone.

> **Important:** an iPhone app cannot change the device's system location by itself. Reloc works by running the **Reloc2 server** on a computer, which rewrites Apple's network-location responses while your iPhone uses it as a Wi‑Fi proxy. This app is the remote control for that server. Without the server running, the Wi‑Fi proxy configured, and an iOS version that Reloc2 supports, nothing changes on the phone.

## What it does

- Search any address or place worldwide, type `lat, lon` directly, or tap the map to drop a pin
- **Drag the pin** to fine-tune the spot: while dragging, the map is frozen, the pin enlarges and follows your finger, and its coordinates update live; releasing looks up the address under the pin
- **This iPhone card + Auto-Configure**: reads the phone's model, iOS version, Wi-Fi/Tailscale addresses and system proxy, reports whether the iOS version still works with Reloc2, picks the server address that matches the phone's network, connects, and checks the Wi-Fi proxy setting. It **runs automatically every time the app opens** and retries by itself when the app returns to the foreground after the server was unreachable — no setup taps needed
- Polished, system-native interface (light and dark mode, iPhone, iOS 17+)
- Accuracy and random-offset controls that map to the server's `acc` and `randomRadius` parameters
- **Saved Places**: bookmark the current pin with a custom name (or its address), jump back to it with one tap, and delete places you no longer need — stored on the iPhone
- **Refresh Location assistant**: step-by-step sheet with a 10-second countdown timer and haptic feedback for the Airplane Mode refresh routine
- **Map conveniences**: one-tap recenter on the pin, live coordinate readout, copy coordinates from the context menu, and haptic feedback on drop, drag and set
- **Set Location**, **Restore Real Location**, and a live "Live on the server" card showing what the server is currently reporting
- Built-in setup guide covering the proxy, the location refresh trick, and cleanup
- Remembers the server address, saved places and tuning values between launches

## What changed in 1.0.5

- **Auto-Configure hardened:** derives the server host from the iPhone's configured Wi-Fi proxy when present, never overwrites the address field while you are editing it, blocks a parallel Connect tap during probing, and clears stale "configured" notes.
- **Saved Places fixed:** saving the same spot updates the existing bookmark instead of duplicating it; "Dropped pin"-style subtitles become the real address once looked up; opening a saved place no longer types its nickname into the search field; the bookmark fills when the current pin is already saved and pre-fills its name.
- **Map fixed:** dragging can no longer leave the map frozen if the app is interrupted; tapping the pin no longer resets its address; coordinate lookups keep the typed coordinates in the search field.
- **Connection fixed:** one shared uncached HTTP session with faster 4-second timeouts; late Set/Restore replies after an address change are ignored; the error message now mentions the Local Network permission.
- **Layout polish:** device-detail rows wrap titles and scale values on narrower iPhones, the compatibility badge no longer squeezes the model name, the server status can show three lines, and the Setup Guide gains an **Open iOS Settings** button.

## Preconfigured for this setup (v1.0.5)

This build is pre-set for the owner's devices and network:

- **Phone:** iPhone 18 Pro Max (6.9-inch, iOS 27; model identifiers `iPhone19,3` and `iPhone19,7`). It stays compatible with Reloc2 while iOS is below 27.3.1; the app shows "Compatible" or "Not supported" based on the real iOS version it reads at runtime.
- **Computer:** `PCPERSONAL`, running the Reloc2 server. A ready-to-run copy with a launcher lives in the sibling `RelocServer` folder on the PC, outside this repo. A Windows scheduled task (**Reloc Server**) starts it hidden at every sign-in and the firewall ports 8463/8464 are already open — see [Server auto-start for this PC](#server-auto-start-for-this-pc).
- **Default server address:** `192.168.0.162:8464` (this PC's Wi-Fi address on Wyrick Wi-Fi 6/7).
- **Automatic fallbacks:** `192.168.1.114:8464` (this PC's Ethernet address on Wyrick StarLink) and `100.108.91.0:8464` (Tailscale). Whichever address answers is saved; **Auto-Configure This iPhone** also prefers the candidate on the same subnet as the phone's own IP.
- **Wi-Fi proxy to enter on the iPhone:** `192.168.0.162:8463` on Wyrick Wi-Fi 6/7, or `192.168.1.114:8463` on Wyrick StarLink.
- All of these values live in `Reloc/Support/AppConfig.swift`.

The auto-configure feature only uses data a sandboxed iOS app is allowed to read: model identifier, iOS version, local IP addresses, and the system proxy dictionary. It cannot read the Wi-Fi SSID, the phone's assigned name, or change iOS settings on its own — the Wi-Fi proxy is still entered once in Settings.

## Requirements

| | |
|---|---|
| Building | Xcode 16 or newer on macOS — or the free GitHub Actions workflow included here |
| Running the app | iOS / iPadOS 17.0 or newer |
| Actually spoofing | Reloc2 server on the same network, manual Wi‑Fi proxy on the iPhone, and an iOS version unaffected by CVE‑2026‑114015 (see the Reloc2 README for the current list) |

## Getting the IPA

### Download the prebuilt IPA

The latest unsigned build is attached to the [v1.0.5 release](https://github.com/chasewyrick/RelocApp/releases/latest):

- Direct download: [`Reloc-unsigned.ipa`](https://github.com/chasewyrick/RelocApp/releases/download/v1.0.5/Reloc-unsigned.ipa) (592,081 bytes)
- SHA-256: `79763a689edfcbbae6c1f02c831f3814574e897281457a902c189f704f536879`
- Or open the repository → **Releases** → **Reloc 1.0.5 - bug-fix + auto-config update (unsigned IPA)** → download `Reloc-unsigned.ipa`.

v1.0.0 through v1.0.4 remain available under their own tags for reference.

**Prefer TestFlight:** build `1.0.5 (2)` is processed and delivered to the internal group **Reloc Testers** — see [Install via TestFlight](#install-via-testflight-90-day-apple-signed-builds).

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

### Install via TestFlight (90-day Apple-signed builds)

Everything needed to upload to TestFlight is already configured: the bundle ID `com.chasewyrick.reloc` is registered, the App Store Connect app **Reloc Controller** exists (the name "Reloc" was already taken on the App Store; the home-screen name stays "Reloc"), and the four App Store Connect secrets are set on this repository.

**Current TestFlight state:** build `1.0.5 (2)` was archived with App Store distribution signing, uploaded, processed (`VALID`), and delivered to the internal group **Reloc Testers** (build `1.0.4 (1)` remains there too). `chasewyrick@icloud.com` is on that group with status *Invited* — open TestFlight on the iPhone and install the newest build.

1. On the iPhone, install **TestFlight** from the App Store and sign in with `chasewyrick@icloud.com`.
2. Accept the invite email / notification (or open TestFlight → **Redeem**), then install **Reloc Controller**.
3. For future builds: **Actions → Upload to TestFlight → Run workflow**. The internal group has automatic distribution enabled, so new Xcode-distributed builds are delivered to its testers automatically; if a build does not appear, open the group → **Builds** and add it manually.

To re-run the full pipeline manually: repository → **Actions** → **Upload to TestFlight** → **Run workflow** (or `gh workflow run testflight.yml -R chasewyrick/RelocApp`), then wait for the green check and 5–15 minutes of Apple processing.

TestFlight builds are signed by Apple and last 90 days without re-signing. See **[TESTFLIGHT.md](TESTFLIGHT.md)** for details, credential rotation, and troubleshooting.

## Using it

1. **Server.** On this PC nothing needs to be started by hand: the **Reloc Server** scheduled task launches the server hidden at every sign-in and the firewall is already open (see [Server auto-start for this PC](#server-auto-start-for-this-pc)). On a different computer, follow the [Reloc2 README](https://github.com/chasewyrick/Reloc2): build it with Go (`go build -o reloc-revived .`) and run it there.
2. **Configure the Wi-Fi proxy on the iPhone (once).** Settings → Wi-Fi → ⓘ next to your network → Configure Proxy → Manual:
   - On **Wyrick Wi-Fi 6/7**: Server `192.168.0.162`, Port `8463`, Authentication off
   - On **Wyrick StarLink**: Server `192.168.1.114`, Port `8463`, Authentication off

   iOS remembers this per network. Turn off VPN and iCloud Private Relay while using Reloc.
3. **Open the app.** Reloc auto-configures itself on launch: it reads the device, picks the matching server address, connects, and saves it — no Connect tap needed. The **Auto-Configure This iPhone** button re-runs it manually at any time.
4. **Pick a place.** Search for an address, type `lat, lon`, tap the map to drop a pin, or **drag the pin** to fine-tune it. Adjust **Accuracy** and **Random offset** if you want, then tap **Set Location**.
5. **Refresh location on the iPhone.** Turn Location Services off → turn Airplane Mode on (make sure Wi‑Fi and Bluetooth are off) → wait about 10 seconds → turn Airplane Mode off → wait for the proxy to reconnect → turn Location Services back on. The new position is picked up by apps that use network location.
6. **When finished.** Tap **Restore Real Location** in the app, and set Configure Proxy back to **Off** in Wi‑Fi settings.

The same steps are available inside the app from the **?** button.

### Server auto-start for this PC

The sibling `RelocServer` folder (not part of this repo) holds the Windows server and its installer:

- `reloc-revived.exe` — Reloc2 server built from the `Reloc2` folder.
- `Install Auto-Start.cmd` — one-time Administrator installer. It allows inbound TCP 8463/8464 in Windows Firewall, registers the **Reloc Server** scheduled task (runs `server-autostart.ps1` hidden at every sign-in with highest privileges), and starts it immediately.
- `Start Reloc Server.cmd` — manual windowed start for troubleshooting; `Stop Reloc Server.cmd` — stop the server.
- `reloc-server.err.log` — log written by the hidden server.

After that one-time install the server needs no attention: signing in to Windows starts it, and the launcher passes the PC's current Wi-Fi IP each time. The iPhone keeps its Wi-Fi proxy setting per network and the app auto-configures on launch, so everyday use is just: open Reloc → search or tap/drag the pin → Set Location.

If the PC's Wi-Fi IP ever changes, the server side follows automatically; the iPhone proxy entry still contains the old IP in that case, so update the proxy server field in Wi-Fi settings and type `<new-ip>:8464` in the app (it is saved).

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
│   │   ├── PlaceSearchService.swift # Nominatim + CLGeocoder search / reverse geocoding
│   │   └── DeviceInspector.swift  # model, iOS version, IPs, system proxy, compatibility
│   ├── Support/AppConfig.swift    # preconfigured server addresses + proxy hints
│   ├── ViewModels/LocationViewModel.swift
│   ├── Views/
│   │   ├── ContentView.swift      # main screen (device card, map/pin, saved places)
│   │   ├── SetupGuideView.swift   # in-app setup instructions
│   │   ├── RefreshGuideView.swift # refresh steps + 10-second timer
│   │   └── ViewStyling.swift      # card style
│   ├── PrivacyInfo.xcprivacy      # required-reason API declaration (UserDefaults)
│   └── Assets.xcassets            # app icon + accent color
├── Reloc.xcodeproj                # Xcode 16 project (synchronized folders)
├── TESTFLIGHT.md                  # TestFlight setup, upload and troubleshooting
├── scripts/
│   ├── make_ipa.sh                # build unsigned IPA on macOS
│   └── generate_icon.py           # regenerates AppIcon.png (Pillow)
└── .github/workflows/
    ├── build-ipa.yml              # unsigned IPA artifact on every push
    └── testflight.yml             # signed archive + upload to App Store Connect
```

## Notes and limitations

- **Network location only.** Reloc2 rewrites Wi‑Fi and cellular positioning responses, not GPS hardware. Indoors it usually sticks; outdoors with a strong GPS fix the phone can still show its real position.
- **iOS version dependent.** Reloc2 relies on a certificate-validation bug; patched versions reject the connection. Per the Reloc2 README the fix landed in iOS/iPadOS 27.3.1, 18.7.13 and 17.7.12, so use it only on versions that are still affected.
- **Geocoding needs internet.** Nominatim is a free public service with fair-use limits; it is only called when you search or drop a pin.
- **No server authentication.** Keep the Reloc server on a trusted Wi‑Fi network or behind a private VPN such as Tailscale.
- **Bundle ID.** The project uses `com.chasewyrick.reloc`. Change it in the target's build settings if your signing tool asks for a unique identifier.
- **Xcode 16+ is required to open the project** because it uses synchronized folders; new Swift files placed under `Reloc/` are picked up automatically.
- Use Reloc only on devices and networks you own or are explicitly authorized to use.
