import SwiftUI
import StoreKit

/// Shown in place of Live, Range and Exercises before the free trial starts
/// and after it ends without an unlock (`Analysis/Access.swift`). History and
/// Settings are never covered. Calm and factual: no countdown, no urgency.
struct AccessView: View {
    @Environment(Purchases.self) private var purchases
    let title: String
    @State private var redeeming = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: purchases.state == .trialEnded ? "lock.open" : "waveform")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                        .padding(.top, 32)
                    Text(purchases.state == .trialEnded ? "Unlock VoiceMapper" : "Start your free trial")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(purchases.state == .trialEnded
                         ? Access.trialEndedNote(price: purchases.unlockPrice)
                         : Access.trialOffer(price: purchases.unlockPrice))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    buttons
                    if let message = purchases.message {
                        Text(message)
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .disabled(purchases.busy)
            .overlay { if purchases.busy { ProgressView() } }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 12) {
            if purchases.state == .notStarted {
                Button {
                    Task { await purchases.startTrial() }
                } label: {
                    Text("Start \(Access.trialDays)-day free trial").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button {
                    Task { await purchases.unlock() }
                } label: {
                    Text("Unlock now (\(purchases.unlockPrice), one time)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            } else {
                Button {
                    Task { await purchases.unlock() }
                } label: {
                    Text("Unlock (\(purchases.unlockPrice), one time)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            HStack(spacing: 24) {
                Button("Restore purchases") { Task { await purchases.restore() } }
                Button("Redeem a code") { redeeming = true }
            }
            .font(.subheadline)
            .padding(.top, 4)
            .offerCodeRedemption(isPresented: $redeeming) { result in
                Task { @MainActor in await purchases.codeRedeemed(result) }
            }
        }
    }
}

extension View {
    /// Swaps in the trial / unlock screen when the trial hasn't started or is
    /// over. The state only changes at launch and on return to the app, so a
    /// running session is never cut short.
    func accessGated(_ title: String) -> some View {
        modifier(AccessGate(title: title))
    }
}

private struct AccessGate: ViewModifier {
    @Environment(Purchases.self) private var purchases
    let title: String

    func body(content: Content) -> some View {
        if !purchases.loaded {
            ProgressView()
        } else if purchases.state.isOpen {
            content
        } else {
            AccessView(title: title)
        }
    }
}
