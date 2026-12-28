import SwiftUI

/// Exercises ▸ Drive practice: set it up before driving, then leave the phone
/// alone (docs/DRIVE_PRACTICE.md).
struct DrivePracticeView: View {
    @Environment(DrivePlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var length: DrivePractice.Length?
    /// Read when the screen opens, not while drawing.
    @State private var input: DrivePractice.Input?

    var body: some View {
        NavigationStack {
            Group {
                switch player.phase {
                case .playing, .paused: playing
                case .finished: finished
                case .idle: if let input { setup(input) } else { ProgressView() }
                }
            }
            .navigationTitle("Drive practice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onChange(of: player.phase, initial: true) { _, phase in
            if phase == .idle { input = player.input() }
        }
        .onDisappear { if player.phase == .finished { player.stop() } }
    }

    // MARK: - Before

    private func setup(_ input: DrivePractice.Input) -> some View {
        let availability = DrivePractice.availability(input)
        let lengths: [DrivePractice.Length] = if case .ready(let l) = availability { l } else { [] }
        let chosen = length.flatMap { lengths.contains($0) ? $0 : nil } ?? lengths.last
        return List {
            Section {
                Text("A spoken version of your exercises to listen to and repeat. It plays through your car's speakers, and you can lock your phone while it runs.")
                Label("Start it before you set off, or say \"Hey Siri, start drive practice in VoiceMapper.\"", systemImage: "car")
                Label("Pause, repeat and skip with your car's media buttons.", systemImage: "playpause")
                Label("The microphone stays off, so there are no readings or strain alerts. Keep it easy, and stop if anything hurts or feels scratchy.", systemImage: "mic.slash")
            } footer: {
                Text("Any extra task can take attention from the road. Skip it in busy traffic, bad weather or whenever you need to focus.")
            }

            if let chosen {
                let session = DrivePractice.session(input, length: chosen)
                Section {
                    if lengths.count > 1 {
                        Picker("Length", selection: Binding(get: { chosen }, set: { length = $0 })) {
                            ForEach(lengths) { l in
                                Text("About \(DrivePractice.session(input, length: l).minutes) min").tag(l)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    ForEach(session.segments.filter { $0.exerciseID != nil }) { Text($0.title) }
                } header: {
                    Text("What you'll do (about \(session.minutes) min)")
                } footer: {
                    Text("Ticks off today's exercises and counts toward your daily cap. It doesn't move your stage or show in History, because the app can't hear you.")
                }
            }

            if let message = availability.message {
                Section { Text(message).foregroundStyle(.secondary) }
            }
            if let error = player.lastError {
                Section { Text(error).foregroundStyle(.secondary) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let chosen {
                Button {
                    Task { await player.start(length: chosen) }
                } label: {
                    Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
        }
    }

    // MARK: - During

    private var playing: some View {
        VStack(spacing: 32) {
            Spacer()
            Text(player.segment?.title ?? "")
                .font(.largeTitle.weight(.semibold))
                .multilineTextAlignment(.center)
            Text("You can lock your phone now.")
                .foregroundStyle(.secondary)
            HStack(spacing: 40) {
                control("Repeat this exercise", "backward.end.fill") { player.restartSegment() }
                control(player.phase == .playing ? "Pause" : "Play",
                        player.phase == .playing ? "pause.circle.fill" : "play.circle.fill", size: 72) { player.togglePause() }
                control("Skip", "forward.end.fill") { player.skip() }
            }
            Spacer()
            Button("Stop") { player.stop() }
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
        .padding()
        .frame(maxWidth: .infinity)
    }

    private func control(_ label: String, _ symbol: String, size: CGFloat = 40, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(minWidth: 56, minHeight: 56)
        }
        .accessibilityLabel(label)
    }

    // MARK: - After

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text("Done").font(.title2.weight(.semibold))
            Text("Rest your voice, and have some water.")
                .foregroundStyle(.secondary)
            Button("Back to exercises") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
