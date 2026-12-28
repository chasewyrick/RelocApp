import SwiftUI
import UIKit

/// Step-by-step companion for the iPhone-side location refresh after the
/// server has been given a new position. Includes a 10-second countdown.
struct RefreshGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var remaining = 10
    @State private var isCounting = false

    private let totalSeconds = 10

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    introCard
                    stepCard(1, "Turn Location Services off", "Settings → Privacy & Security → Location Services → turn it off.")
                    stepCard(2, "Switch Airplane Mode on", "Open Control Center and turn on Airplane Mode. Make sure Wi-Fi and Bluetooth stay off.")
                    timerCard
                    stepCard(4, "Turn Airplane Mode off", "Wait until Wi-Fi reconnects. The server card in Reloc should turn green again; if it does not, reopen the app and it reconnects by itself.")
                    stepCard(5, "Turn Location Services back on", "Apps that use network location now report the spot you set on the server.")
                    noteCard
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Refresh Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: - Cards

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Apply the new location on this iPhone")
                .font(.headline)
            Text("Your server already has the new spot. Follow these steps on the iPhone in order; the timer keeps the 10-second wait honest.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    private func stepCard(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            stepNumber(number)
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

    private func stepNumber(_ number: Int) -> some View {
        Text("\(number)")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.white)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Color.accentColor))
    }

    private var timerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                stepNumber(3)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wait 10 seconds")
                        .font(.subheadline.weight(.semibold))
                    Text("Start the timer when Airplane Mode comes on, then let it finish before continuing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(0.15), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.3), value: progress)
                VStack(spacing: 0) {
                    Text("\(remaining)")
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("seconds")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .animation(.easeInOut(duration: 0.2), value: remaining)
            }
            .frame(width: 138, height: 138)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(remaining == 0 ? "Timer finished" : "\(remaining) seconds remaining")

            Button {
                if isCounting {
                    isCounting = false
                } else {
                    if remaining == 0 {
                        remaining = totalSeconds
                    }
                    isCounting = true
                }
            } label: {
                Label(
                    isCounting ? "Pause" : (remaining == 0 ? "Start Again" : "Start 10-Second Timer"),
                    systemImage: isCounting ? "pause.fill" : "timer"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("timerButton")

            Text(remaining == 0
                 ? "Time's up — turn Airplane Mode off and continue with step 4."
                 : "Tip: if you pause, the countdown resumes from where you stopped.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("timerTip")
        }
        .cardStyle()
        .task(id: isCounting) {
            guard isCounting else { return }
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
            }
            isCounting = false
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Still showing the old spot?", systemImage: "info.circle")
                .font(.subheadline.weight(.semibold))
            Text("• Wait a few more seconds and toggle Location Services off and on again.\n• Reload or reopen the app that uses your location.\n• Outdoors with a clear sky, GPS can override the network position and show where you really are.\n• When you are finished, tap Restore Real Location in Reloc and set the Wi-Fi proxy back to Off.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    private var progress: Double {
        Double(totalSeconds - remaining) / Double(totalSeconds)
    }
}

#Preview {
    RefreshGuideView()
}
