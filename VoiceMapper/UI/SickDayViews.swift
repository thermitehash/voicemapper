import SwiftUI
import SwiftData

/// Top of the Exercises tab while sick day mode is on (S20, docs/SICK_DAYS.md).
struct SickDayCard: View {
    let since: Date
    let checkVoice: () -> Void

    private var day: Int { SickDay.day(since: since) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Sick day mode · day \(day)", systemImage: "cup.and.saucer.fill")
                .font(.headline)
            Text("Gentle exercises only, no pitch targets, and a \(SickDay.capMinutes)-minute cap. A cold can swell the vocal folds and lower or narrow your range for a while: that's the illness, not lost progress.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if day >= SickDay.longIllnessDays {
                Label("You've been in sick day mode for \(day) days. If you're still hoarse after \(SickDay.hoarsenessWeeks) weeks, see a doctor. See one sooner if you have pain, trouble breathing or swallowing, or cough up blood.",
                      systemImage: "stethoscope")
                    .font(.subheadline)
                    .padding(10)
                    .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text("See a doctor if you have pain, trouble breathing or swallowing, cough up blood, or stay hoarse for more than \(SickDay.hoarsenessWeeks) weeks.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("I feel better: check my voice", action: checkVoice)
                .buttonStyle(.borderedProminent)
            Button("Turn off without a check") { SickDay.end() }
                .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}

/// Back-to-baseline check: a short hum and two slides, compared with the
/// usual practice range from before the illness and with the baseline's
/// clarity. Reports both ends of the range alike; the user decides whether to
/// leave sick day mode.
struct RecoveryCheckView: View {
    @Environment(AudioEngine.self) private var audio
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PracticeSession.start) private var sessions: [PracticeSession]
    @Query private var baselines: [Baseline]
    @AppStorage(SickDay.sinceKey) private var sickSince = 0.0

    @State private var step = 0
    @State private var stepElapsed = 0.0
    @State private var pitchSamples: [Double] = []
    @State private var qualitySamples: [VoiceQuality] = []
    @State private var finished = false
    @State private var startedCapture = false

    private static let tick = 0.1
    private let steps = SickDay.checkSteps

    private var report: SickDay.Recovery? {
        SickDay.recovery(
            pitchHz: pitchSamples, tick: Self.tick, quality: QualitySummary(qualitySamples),
            baseline: baselines.first?.quality,
            usual: SickDay.usualRange(sessions, before: Date(timeIntervalSince1970: sickSince)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if finished { result } else { running }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                if !finished {
                    Button {
                        Task { await toggleCapture() }
                    } label: {
                        Label(audio.isListening ? "Pause" : "Start", systemImage: audio.isListening ? "pause.fill" : "mic")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(audio.micPermission == .denied)
                    .padding()
                    .background(.bar)
                }
            }
            .navigationTitle("Voice check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.tick))
                    if audio.isListening && !finished { advance() }
                }
            }
            .onDisappear {
                if startedCapture { Task { await audio.setListening(false) } }
            }
        }
    }

    private var running: some View {
        let current = steps[min(step, steps.count - 1)]
        return VStack(alignment: .leading, spacing: 12) {
            Text("About a minute. It compares today's range with your usual practice range from before you were unwell, and your clarity with your baseline.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(audio.pitch?.note.name ?? "–")
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .foregroundStyle(audio.pitch == nil ? .tertiary : .primary)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(audio.pitch.map { "Current note \($0.note.name)" } ?? "No note")
            Text("Step \(min(step, steps.count - 1) + 1) of \(steps.count)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(regional: current.text)
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
            ProgressView(value: min(stepElapsed / current.seconds, 1))
            if audio.isNoisy && audio.isListening {
                NoiseBanner()
            }
        }
    }

    @ViewBuilder private var result: some View {
        if let report {
            Label(report.looksBack ? "Your voice looks ready" : "Not quite back yet",
                  systemImage: report.looksBack ? "checkmark.circle.fill" : "cup.and.saucer.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(report.looksBack ? .green : .blue)
            ForEach(SickDay.summary(report), id: \.self) { Text($0) }
            Text("Only you know how your throat feels. These readings are a guide, not a diagnosis.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                SickDay.end()
                dismiss()
            } label: {
                Text("Back to my usual plan").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button {
                dismiss()
            } label: {
                Text("Stay in sick day mode").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        } else {
            Text("The mic heard too little voice to compare. Tap Start and hum or slide aloud.")
            Button("Try again") { restart() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func toggleCapture() async {
        if audio.isListening {
            await audio.setListening(false)
        } else {
            await audio.setListening(true)
            if audio.isListening { startedCapture = true }
        }
    }

    private func advance() {
        if let pitch = audio.pitch {
            pitchSamples.append(pitch.frequency)
            // Noise lowers clarity, so noisy moments are left out of it.
            if !audio.isNoisy, let q = audio.quality { qualitySamples.append(q) }
        }
        stepElapsed += Self.tick
        guard stepElapsed >= steps[min(step, steps.count - 1)].seconds else { return }
        stepElapsed = 0
        if step + 1 < steps.count {
            step += 1
        } else {
            finished = true
            if startedCapture {
                startedCapture = false
                Task { await audio.setListening(false) }
            }
        }
    }

    private func restart() {
        step = 0; stepElapsed = 0; pitchSamples = []; qualitySamples = []; finished = false
    }
}
