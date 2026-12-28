import SwiftUI
import SwiftData

@main
struct VoiceMapperApp: App {
    @State private var audio = AudioEngine()
    private let container: ModelContainer
    @State private var recorder: SessionRecorder
    @State private var strain: StrainGuard
    @State private var lock = AppLock()
    @State private var purchases: Purchases
    @State private var drive: DrivePlayer
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let container = try! ModelContainer(for: PracticeSession.self, GridCellCount.self, Baseline.self,
                                               ExerciseResult.self, StrainEvent.self, DriveSession.self)
        let audio = AudioEngine()
        self.container = container
        _audio = State(initialValue: audio)
        let strain = StrainGuard()
        _strain = State(initialValue: strain)
        let recorder = SessionRecorder(audio: audio, context: container.mainContext, strain: strain)
        _recorder = State(initialValue: recorder)
        let purchases = Purchases()
        _purchases = State(initialValue: purchases)
        _drive = State(initialValue: DrivePlayer(audio: audio, strain: strain, recorder: recorder,
                                                 purchases: purchases, context: container.mainContext))
    }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(audio)
                .environment(strain)
                .environment(recorder)
                .environment(lock)
                .environment(purchases)
                .environment(drive)
                .task { await purchases.refresh() }
                .task {
                    #if DEBUG
                    DebugSeed.apply(context: container.mainContext, audio: audio)
                    #endif
                    recorder.run()
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await purchases.refresh() }
            }
            if phase == .background {
                recorder.finish()
                lock.lockIfEnabled()
            }
        }
    }
}

/// Onboarding until it's finished, then the tabs; the Face ID lock covers both.
private struct AppRoot: View {
    @AppStorage(OnboardingView.doneKey) private var onboarded = false
    @Environment(AppLock.self) private var lock
    @Environment(AudioEngine.self) private var audio
    @Environment(Purchases.self) private var purchases
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if onboarded {
                RootTabView()
            } else {
                OnboardingView()
            }
            if covered {
                LockScreen().transition(.opacity)
            }
        }
        .animation(.default, value: onboarded)
        // The cover appears at once (no fade), so the app-switcher snapshot,
        // taken as the app leaves the foreground, can't catch it half drawn.
        // It fades only on the way out.
        .animation(covered ? nil : .default, value: covered)
        .onChange(of: lock.isLocked) { _, locked in
            if locked {
                Task {
                    await audio.setHearYourself(false)
                    await audio.setListening(false)
                }
            }
        }
        .onChange(of: purchases.state.isOpen) { _, open in
            // Only changes at launch or on return to the app, never mid-session.
            if !open {
                Task {
                    await audio.setHearYourself(false)
                    await audio.setListening(false)
                }
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await lock.unlockOnActivation() }
        }
    }

    /// Locked, or the lock is on and the app is inactive (app switcher,
    /// Control Centre) or in the background.
    private var covered: Bool {
        lock.isLocked || (lock.isEnabled && scenePhase != .active)
    }
}
