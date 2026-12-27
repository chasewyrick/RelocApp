import SwiftUI
import UIKit

struct SetupGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    introCard
                    stepCard(
                        1,
                        "Start the server",
                        "Run the Reloc server from the Reloc2 project on a computer connected to the same Wi-Fi network. Its window prints the address and ports to use."
                    )
                    stepCard(2, "Point your iPhone at the proxy", proxyStepDetail)
                    stepCard(3, "Auto-configure and connect", connectStepDetail)
                    stepCard(
                        4,
                        "Pick a place and set it",
                        "Search for an address, or tap the map to drop a pin and drag the pin to fine-tune it. Adjust accuracy if you like, then tap Set Location."
                    )
                    stepCard(
                        5,
                        "Refresh location on your iPhone",
                        "After Set Location, tap Refresh Location on the main screen. It shows the steps and a 10-second timer: turn Location Services off, switch Airplane Mode on (make sure Wi-Fi and Bluetooth stay off), wait, switch Airplane Mode off, wait for Wi-Fi to reconnect, then turn Location Services back on."
                    )
                    stepCard(
                        6,
                        "Undo when you are finished",
                        "Tap Restore Real Location here, then set Configure Proxy back to Off in Wi-Fi settings."
                    )
                    noteCard
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Setup Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var proxyStepDetail: String {
        let hints = AppConfig.proxyHints
            .map { "\($0.address) on \($0.network)" }
            .joined(separator: ", or ")
        return "Open Settings → Wi-Fi → ⓘ next to your network → Configure Proxy → Manual. Use \(hints). Authentication: off. Turn off VPN and iCloud Private Relay while using Reloc."
    }

    private var connectStepDetail: String {
        "Reloc does this automatically every time it opens: it reads the phone's model, iOS version and Wi-Fi network, picks the right server address, and connects. To re-run it by hand, tap Auto-Configure This iPhone on the main screen."
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How Reloc works")
                .font(.headline)
            Text("An iPhone app cannot change the device's system location on its own. Reloc Server runs on your computer, rewrites Apple's network location responses, and this app tells it where you want to appear.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    private func stepCard(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .cardStyle()
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Good to know", systemImage: "info.circle")
                .font(.subheadline.weight(.semibold))
            Text("• Reloc changes Wi-Fi and cellular (network) location, not GPS. Outdoors with a strong GPS signal, your iPhone may still show its real position.\n• Only iOS and iPadOS versions affected by CVE-2026-114015 can use the proxy. Devices that are already patched reject the connection.\n• If the app can't reach the server, open Settings → Privacy & Security → Local Network and make sure Reloc is allowed.\n• The server has no built-in authentication. Only use it on a trusted Wi-Fi network or through a private VPN such as Tailscale.\n• Only change location on devices you own or are authorized to use.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Open iOS Settings", systemImage: "gearshape")
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .cardStyle()
    }
}

#Preview {
    SetupGuideView()
}
