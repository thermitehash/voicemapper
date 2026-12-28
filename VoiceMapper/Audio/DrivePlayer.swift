import AVFoundation
import MediaPlayer
import Observation
import SwiftData

/// Plays a `DrivePractice` session through whatever the phone is connected to
/// (CarPlay, Bluetooth, a cable). The mic is never on: Apple's CarPlay guide
/// says not to record while CarPlay is active, and a moving car is too noisy
/// for the readings. See docs/DRIVE_PRACTICE.md.
@MainActor
@Observable
final class DrivePlayer {
    /// Set at launch, so the Siri shortcut can start a session without the UI.
    static private(set) var shared: DrivePlayer?

    enum Phase: Equatable { case idle, playing, paused, finished }

    private(set) var phase: Phase = .idle
    private(set) var session: DrivePractice.Session?
    private(set) var segmentIndex = 0
    private(set) var lastError: String?

    var segment: DrivePractice.Segment? {
        guard let session, session.segments.indices.contains(segmentIndex) else { return nil }
        return session.segments[segmentIndex]
    }
    var isActive: Bool { phase == .playing || phase == .paused }

    @ObservationIgnored private let audio: AudioEngine
    @ObservationIgnored private let strain: StrainGuard
    @ObservationIgnored private let recorder: SessionRecorder
    @ObservationIgnored private let purchases: Purchases
    @ObservationIgnored private let context: ModelContext

    @ObservationIgnored private let speaker = Speaker()
    @ObservationIgnored private var tones: ToneOutput?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cueIndex = 0
    /// Playing time before the current stretch, and when that stretch began.
    @ObservationIgnored private var playedBefore = 0.0
    @ObservationIgnored private var playingSince: Date?
    @ObservationIgnored private var record: DriveSession?
    @ObservationIgnored private var pausedByInterruption = false
    @ObservationIgnored private var commandTargets: [(MPRemoteCommand, Any)] = []

    private var played: Double { playedBefore + (playingSince.map { Date.now.timeIntervalSince($0) } ?? 0) }

    init(audio: AudioEngine, strain: StrainGuard, recorder: SessionRecorder, purchases: Purchases, context: ModelContext) {
        self.audio = audio
        self.strain = strain
        self.recorder = recorder
        self.purchases = purchases
        self.context = context
        audio.willCapture = { [weak self] in self?.stop() }
        observeSession()
        Self.shared = self
    }

    // MARK: - What can be played

    /// Everything the session rules need, read fresh from the stores.
    func input() -> DrivePractice.Input {
        let d = UserDefaults.standard
        let results = ((try? context.fetch(FetchDescriptor<ExerciseResult>(sortBy: [SortDescriptor(\.date)]))) ?? [])
            .filter { $0.passed && !$0.sick }
        let baseline = try? context.fetch(FetchDescriptor<Baseline>()).first
        recorder.refreshToday()
        let cap = strain.capMinutes
        return DrivePractice.Input(
            stage: Progression.stage(stored: d.object(forKey: Progression.stageKey) as? Int ?? 1),
            donePhone: Set(results.map(\.exerciseID)),
            doneToday: ExerciseLog.done(in: d.string(forKey: ExerciseLog.key) ?? ""),
            baselineHz: baseline?.medianHz,
            passedHoldMidi: results.last { $0.exerciseID == Exercise.holdID && $0.targetMidi != nil }?.targetMidi,
            remainingMinutes: Int((Double(cap) * 60 - strain.todaySeconds) / 60),
            sick: SickDay.isOnNow(),
            resting: strain.restUntil.map { $0 > .now } ?? false,
            isOpen: purchases.state.isOpen,
            easingIn: recorder.easingIn())
    }

    // MARK: - Controls

    /// Starts a session, or says why it can't. `length` nil picks the longest that fits.
    @discardableResult
    func start(length: DrivePractice.Length? = nil) async -> DrivePractice.Availability {
        // Started by Siri before the app has checked its purchases.
        if !purchases.loaded { await purchases.refresh() }
        let input = input()
        let availability = DrivePractice.availability(input)
        guard case .ready(let lengths) = availability else { return availability }
        let chosen = length.flatMap { lengths.contains($0) ? $0 : nil } ?? lengths.last ?? .short

        stop()
        await audio.setHearYourself(false)
        await audio.setListening(false)
        recorder.finish()
        lastError = nil
        session = DrivePractice.session(input, length: chosen)
        segmentIndex = 0
        cueIndex = 0
        playedBefore = 0
        installCommands()
        play()
        return availability
    }

    func togglePause() { phase == .playing ? pause() : resume() }

    func pause() {
        guard phase == .playing else { return }
        haltOutput()
        phase = .paused
        save()
        updateNowPlaying()
    }

    func resume() {
        guard phase == .paused, let segment else { return }
        // Say the current instruction again, so the driver isn't lost.
        cueIndex = DrivePractice.resumeIndex(cues: segment.cues, at: cueIndex)
        play()
    }

    /// On to the next exercise. The skipped one isn't ticked off.
    func skip() {
        guard isActive, let session else { return }
        haltOutput()
        advance(in: session)
    }

    /// This exercise again, from its start.
    func restartSegment() {
        guard isActive else { return }
        haltOutput()
        cueIndex = 0
        play()
    }

    /// Ends the session and hands the audio back to the car.
    func stop() {
        guard isActive else {
            if phase == .finished { phase = .idle; session = nil }
            return
        }
        end(.idle)
    }

    // MARK: - Playing

    private func play() {
        do {
            // Spoken audio, not mixable: directions and calls interrupt it and
            // the car's buttons control it.
            let shared = AVAudioSession.sharedInstance()
            try shared.setCategory(.playback, mode: .spokenAudio)
            try shared.setActive(true)
            if tones == nil { tones = try ToneOutput() }
        } catch {
            let message = "Couldn't start audio: \(error.localizedDescription)"
            end(.idle)
            lastError = message
            return
        }
        pausedByInterruption = false
        phase = .playing
        playingSince = .now
        updateNowPlaying()
        task = Task { [weak self] in await self?.runSegment() }
    }

    private func runSegment() async {
        guard let session, let segment else { return }
        while cueIndex < segment.cues.count {
            await perform(segment.cues[cueIndex])
            if Task.isCancelled { return }
            cueIndex += 1
        }
        if let id = segment.exerciseID {
            let d = UserDefaults.standard
            d.set(ExerciseLog.marking(id, in: d.string(forKey: ExerciseLog.key) ?? ""), forKey: ExerciseLog.key)
        }
        haltOutput(keepTones: true)
        advance(in: session)
    }

    private func advance(in session: DrivePractice.Session) {
        save()
        segmentIndex = DrivePractice.next(after: segmentIndex, in: session, played: played)
        cueIndex = 0
        if segmentIndex < session.segments.count { play() } else { end(.finished) }
    }

    private func perform(_ cue: DrivePractice.Cue) async {
        switch cue {
        case .say(let text):
            await speaker.say(RegionalSpelling.apply(text))
        case .tone(let midi, let seconds):
            tones?.play([midi], seconds: seconds)
            try? await Task.sleep(for: .seconds(seconds))
        case .glide(let notes, let seconds):
            tones?.play(notes, seconds: seconds)
            try? await Task.sleep(for: .seconds(seconds))
        case .wait(let seconds):
            try? await Task.sleep(for: .seconds(seconds))
        }
    }

    /// Stops the sound and the clock, keeping the place. The tone engine also
    /// keeps iOS from suspending the app in the quiet gaps, so it stays on
    /// between exercises.
    private func haltOutput(keepTones: Bool = false) {
        playedBefore = played
        playingSince = nil
        task?.cancel()
        task = nil
        speaker.stop()
        if !keepTones {
            tones?.stop()
            tones = nil
        }
    }

    private func end(_ final: Phase) {
        haltOutput()
        save()
        record = nil
        pausedByInterruption = false
        phase = final
        if final == .idle { session = nil }
        removeCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        // Back to the category the mic picker and the Listen button expect.
        audio.prepareIdleSession()
        recorder.refreshToday()
    }

    /// Keeps today's minutes up to date as it goes, so they count towards the
    /// daily cap even if the app is closed mid-drive.
    private func save() {
        guard played >= 5 else { return }
        if let record {
            record.seconds = played
        } else {
            let new = DriveSession(date: .now, seconds: played)
            context.insert(new)
            record = new
        }
        try? context.save()
    }

    // MARK: - The car's screen and buttons

    private func updateNowPlaying() {
        guard let segment else { return }
        // Only these neutral words reach the car's screen.
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: segment.title,
            MPMediaItemPropertyArtist: "VoiceMapper",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: played,
            MPNowPlayingInfoPropertyPlaybackRate: phase == .playing ? 1.0 : 0.0,
        ]
    }

    private func installCommands() {
        removeCommands()
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { $0.resume() }
        add(center.pauseCommand) { $0.pause() }
        add(center.togglePlayPauseCommand) { $0.togglePause() }
        add(center.nextTrackCommand) { $0.skip() }
        add(center.previousTrackCommand) { $0.restartSegment() }
        add(center.stopCommand) { $0.stop() }
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (DrivePlayer) -> Void) {
        command.isEnabled = true
        // @Sendable: not promised to arrive on the main thread.
        let target = command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in
                if let self { action(self) }
            }
            return .success
        }
        commandTargets.append((command, target))
    }

    private func removeCommands() {
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets = []
    }

    // MARK: - Calls, directions and disconnecting

    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                guard let self else { return }
                if type == .began, self.phase == .playing {
                    self.pause()
                    self.pausedByInterruption = true
                } else if type == .ended, self.pausedByInterruption {
                    self.pausedByInterruption = false
                    if options.contains(.shouldResume) { self.resume() }
                }
            }
        }
        // The car was switched off or disconnected: don't carry on out loud from the phone.
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.pause() }
        }
        // The engine stops itself when the output format changes (e.g. the car connects).
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            let changed = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, self.phase == .playing, let tones = self.tones, changed == tones.engineID else { return }
                self.pause()
                self.resume()
            }
        }
    }
}

/// Speaks one line at a time with the iPhone's own voice and waits for it to finish.
@MainActor
private final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var current: (id: UUID, done: CheckedContinuation<Void, Never>)?

    /// A line with its own ID. Its memory address won't do: iOS reuses the
    /// address straight away, so a skipped line would end the next one.
    private final class Line: AVSpeechUtterance {
        let id = UUID()
    }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func say(_ text: String) async {
        guard !Task.isCancelled else { return }
        let utterance = Line(string: text)
        utterance.voice = Self.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.postUtteranceDelay = 0.3
        await withCheckedContinuation { done in
            current = (utterance.id, done)
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        finish(nil)
    }

    /// `id` nil finishes whatever is current; otherwise only that utterance,
    /// so a late callback from a stopped line can't end the next one.
    private func finish(_ id: UUID?) {
        guard let current, id == nil || id == current.id else { return }
        self.current = nil
        current.done.resume()
    }

    /// The best installed voice in the user's own English.
    private static var voice: AVSpeechSynthesisVoice? {
        let language = switch RegionalSpelling.variant() {
        case .american, .canadian: "en-US"
        case .australian, .newZealand: "en-AU"
        case .british: "en-GB"
        }
        let better = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == language && $0.quality != .default && !$0.voiceTraits.contains(.isPersonalVoice) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        return better ?? AVSpeechSynthesisVoice(language: language)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard let id = (utterance as? Line)?.id else { return }
        Task { @MainActor in self.finish(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        guard let id = (utterance as? Line)?.id else { return }
        Task { @MainActor in self.finish(id) }
    }
}

/// Practice tones, made on the phone. Between tones the engine plays silence,
/// which keeps the session alive with the phone locked.
@MainActor
private final class ToneOutput {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private static let rate = 44_100.0

    var engineID: ObjectIdentifier { ObjectIdentifier(engine) }

    init() throws {
        format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        player.play()
        scheduleSilence()
    }

    func stop() {
        player.stop()
        engine.stop()
    }

    /// One steady note, or a smooth slide through several.
    func play(_ notes: [Int], seconds: Double) {
        guard engine.isRunning, let buffer = buffer(seconds: seconds) else { return }
        let samples = buffer.floatChannelData![0]
        let count = Int(buffer.frameLength)
        var phase = 0.0
        for n in 0..<count {
            let t = Double(n) / Double(count)
            let position = t * Double(notes.count - 1)
            let i = min(Int(position), max(notes.count - 2, 0))
            let from = Double(notes[i]), to = Double(notes[min(i + 1, notes.count - 1)])
            let eased = (1 - cos(.pi * (position - Double(i)))) / 2
            phase += 2 * .pi * 440 * pow(2, (from + (to - from) * eased - 69) / 12) / Self.rate
            // A few soft harmonics, so low notes still carry on car speakers.
            let wave = sin(phase) + 0.4 * sin(2 * phase) + 0.2 * sin(3 * phase)
            let edge = min(1, min(Double(n), Double(count - n)) / (0.05 * Self.rate))
            samples[n] = Float(0.18 * wave * edge)
        }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        scheduleSilence()
    }

    private func scheduleSilence() {
        guard let silence = buffer(seconds: 1) else { return }
        silence.floatChannelData![0].update(repeating: 0, count: Int(silence.frameLength))
        player.scheduleBuffer(silence, at: nil, options: .loops)
    }

    private func buffer(seconds: Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(seconds * Self.rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)
        buffer?.frameLength = frames
        return buffer
    }
}
