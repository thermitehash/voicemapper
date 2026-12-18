import SwiftUI

/// The five main tabs, matching docs/WIREFRAMES.md.
enum AppTab: Hashable {
    case live, range, exercises, history, settings
}

struct RootTabView: View {
    @Environment(StrainGuard.self) private var strain
    @Environment(SessionRecorder.self) private var recorder
    @State private var selection: AppTab = Self.initialTab
    @AppStorage(Palette.key) private var colourBlind = false

    /// Debug builds accept `-debugTab exercises` (etc.) so simulator
    /// screenshots can open on any tab.
    private static var initialTab: AppTab {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "debugTab") {
        case "range": return .range
        case "exercises": return .exercises
        case "history": return .history
        case "settings": return .settings
        default: return .live
        }
        #else
        return .live
        #endif
    }

    var body: some View {
        TabView(selection: $selection) {
            LiveView()
                .accessGated("Live")
                .tabItem { Label("Live", systemImage: "waveform") }
                .tag(AppTab.live)

            RangeTableView()
                .accessGated("Range")
                .tabItem { Label("Range", systemImage: "music.note.list") }
                .tag(AppTab.range)

            ExercisesView()
                .accessGated("Exercises")
                .tabItem { Label("Exercises", systemImage: "figure.mind.and.body") }
                .tag(AppTab.exercises)

            HistoryView()
                .tabItem { Label("History", systemImage: "chart.xyaxis.line") }
                .tag(AppTab.history)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .id(colourBlind)  // zone colours are cached; rebuild the tabs on change
        .onChange(of: colourBlind, initial: true) { _, on in Palette.colourBlind = on }
        .overlay { SafetyAlertOverlay() }
        .alert("Keep this session?", isPresented: noisyPromptShown, presenting: recorder.noisySession) { session in
            Button("Keep") { recorder.noisySession = nil }
            Button("Delete", role: .destructive) { recorder.delete(session) }
        } message: { session in
            Text("About \(Int(((session.noisyShare ?? 0) * 100).rounded()))% of it had loud background noise, so its readings may be off.")
        }
        .alert("Is your voice under the weather?", isPresented: sickPromptShown,
               presenting: recorder.sickPromptSession) { session in
            Button("Turn on sick day mode") { recorder.acceptSickPrompt(session) }
            Button("No, I'm fine", role: .cancel) { recorder.sickPromptSession = nil }
        } message: { _ in
            Text("Your voice sounded less clear and steady than your baseline for this whole session. If you have a cold, a sore throat or a blocked nose, sick day mode switches to gentle exercises and keeps these days out of your trends. Only you can tell: this is a guess from the mic, not a diagnosis.")
        }
        .animation(.default, value: strain.alert)
    }

    private var sickPromptShown: Binding<Bool> {
        Binding(get: { recorder.sickPromptSession != nil && recorder.noisySession == nil && strain.alert == nil },
                set: { if !$0 { recorder.sickPromptSession = nil } })
    }

    private var noisyPromptShown: Binding<Bool> {
        Binding(get: { recorder.noisySession != nil && strain.alert == nil },
                set: { if !$0 { recorder.noisySession = nil } })
    }
}
