import Foundation
import Observation
import SwiftData

/// Watches the audio engine and saves a `PracticeSession` each time capturing
/// runs and stops. Samples the latest readings 5×/second.
@MainActor
@Observable
final class SessionRecorder {
    static let tick = 0.2
    /// Sessions with less voiced time than this are discarded as accidental taps.
    static let minimumVoiced = 3.0
    /// A saved session noisier than this asks whether to keep it.
    static let noisyPromptShare = 0.3

    /// Just-saved session with a lot of background noise, awaiting Keep/Delete.
    var noisySession: PracticeSession?
    /// Just-saved session whose clarity and steadiness sat well off the
    /// baseline, asking "Is your voice under the weather?" (S20). Only asks.
    var sickPromptSession: PracticeSession?

    @ObservationIgnored private let audio: AudioEngine
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let strain: StrainGuard
    @ObservationIgnored private var task: Task<Void, Never>?

    @ObservationIgnored private var start: Date?
    /// Sick day mode was on when this session began: the session is tagged sick.
    @ObservationIgnored private var sickAtStart = false
    @ObservationIgnored private var hz: [Double] = []
    @ObservationIgnored private var noisyTicks = 0
    @ObservationIgnored private var scores: [Double] = []
    @ObservationIgnored private var qualities: [VoiceQuality] = []
    @ObservationIgnored private var cells: [Int: [Int: Double]] = [:]  // midi → bin → seconds

    init(audio: AudioEngine, context: ModelContext, strain: StrainGuard) {
        self.audio = audio
        self.context = context
        self.strain = strain
    }

    func run() {
        guard task == nil else { return }
        strain.setToday(practicedToday())
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.tick))
                self?.sample()
            }
        }
    }

    private func sample() {
        let capturing = audio.isListening || audio.isHearingYourself
        guard capturing else { finish(); return }
        if start == nil { begin() }
        // Noise skews the quality measures, so they're left out while noisy.
        let quality = audio.isNoisy ? nil : audio.quality
        let hadAlert = strain.alert != nil
        strain.observe(tick: Self.tick, pitch: audio.pitch?.frequency, quality: quality, noisy: audio.isNoisy)
        if !hadAlert, case .strain = strain.alert {
            context.insert(StrainEvent(date: .now))
            try? context.save()
        }
        guard let pitch = audio.pitch else { return }
        hz.append(pitch.frequency)
        if audio.isNoisy { noisyTicks += 1 }
        if let quality { qualities.append(quality) }
        if let r = audio.resonance {
            scores.append(r.score)
            cells[pitch.note.midi, default: [:]][GridCellCount.bin(forResonance: r.score), default: 0] += Self.tick
        }
    }

    private func begin() {
        start = .now
        sickAtStart = SickDay.isOnNow()
        let baseline = try? context.fetch(FetchDescriptor<Baseline>()).first
        let defaults = UserDefaults.standard
        let goal = GoalRange(low: defaults.integer(forKey: GoalRange.lowKey), high: defaults.integer(forKey: GoalRange.highKey))
        // While sick, strain is judged against the first minute of today's
        // voice, not the healthy baseline: a cold alone shouldn't set off
        // alerts, but getting worse during practice still does.
        strain.beginSession(priorToday: practicedToday(), baseline: sickAtStart ? nil : baseline?.quality,
                            topHz: StrainGuard.comfortableTop(baselineHz: baseline?.medianHz, goal: goal),
                            limits: easingIn() ? .easingIn : .normal)
    }

    /// The first practice days after a long break ease back in (docs/LONG_BREAKS.md).
    func easingIn() -> Bool {
        LongBreak.easingIn(sessions: (try? context.fetch(FetchDescriptor<PracticeSession>())) ?? [],
                           results: (try? context.fetch(FetchDescriptor<ExerciseResult>())) ?? [],
                           strainDates: ((try? context.fetch(FetchDescriptor<StrainEvent>())) ?? []).map(\.date),
                           sickSince: UserDefaults.standard.double(forKey: SickDay.sinceKey))
    }

    /// Updates today's total after Drive practice. A no-op while capturing,
    /// when the strain guard is already counting.
    func refreshToday() {
        if start == nil { strain.setToday(practicedToday()) }
    }

    /// Practice seconds since midnight: saved sessions plus Drive practice.
    private func practicedToday() -> Double {
        let midnight = Calendar.current.startOfDay(for: .now)
        let today = FetchDescriptor<PracticeSession>(predicate: #Predicate { $0.start >= midnight })
        let drives = FetchDescriptor<DriveSession>(predicate: #Predicate { $0.date >= midnight })
        return ((try? context.fetch(today)) ?? []).reduce(0) { $0 + $1.duration }
            + ((try? context.fetch(drives)) ?? []).reduce(0) { $0 + $1.seconds }
    }

    /// Saves the open session (if worth keeping). Also called when the app backgrounds.
    func finish() {
        defer {
            if start != nil {
                strain.endSession()
                strain.setToday(practicedToday())
            }
            start = nil; hz = []; noisyTicks = 0; scores = []; qualities = []; cells = [:]; sickAtStart = false
        }
        guard let start else { return }
        let voiced = Double(hz.count) * Self.tick
        guard voiced >= Self.minimumVoiced,
              let med = median(hz), let lo = percentile(hz, 0.1), let hi = percentile(hz, 0.9) else { return }
        let session = PracticeSession(
            start: start, duration: Date.now.timeIntervalSince(start), voicedSeconds: voiced,
            medianHz: med, p10Hz: lo, p90Hz: hi, medianResonance: median(scores))
        session.quality = QualitySummary(qualities)
        session.noisyShare = Double(noisyTicks) / Double(hz.count)
        session.sick = sickAtStart
        context.insert(session)
        for (midi, bins) in cells {
            for (bin, seconds) in bins {
                session.cells.append(GridCellCount(pitchMidi: midi, resonanceBin: bin, seconds: seconds))
            }
        }
        try? context.save()
        if session.noisyShare ?? 0 >= Self.noisyPromptShare { noisySession = session }
        let defaults = UserDefaults.standard
        let baseline = try? context.fetch(FetchDescriptor<Baseline>()).first
        if SickDay.suggests(session: session.quality, voicedSeconds: voiced, noisyShare: session.noisyShare,
                            baseline: baseline?.quality, sickSince: defaults.double(forKey: SickDay.sinceKey),
                            lastPromptDay: defaults.double(forKey: SickDay.promptedKey)) {
            defaults.set(Calendar.current.startOfDay(for: .now).timeIntervalSince1970, forKey: SickDay.promptedKey)
            sickPromptSession = session
        }
    }

    // MARK: - Sick days (S20)

    /// Tags a session, and the exercises done during it, as sick (or not).
    /// Sick sessions stay out of trends, the heat map and progression.
    func setSick(_ session: PracticeSession, _ sick: Bool) {
        session.sick = sick
        let from = session.start, to = session.start.addingTimeInterval(session.duration)
        let during = FetchDescriptor<ExerciseResult>(predicate: #Predicate { $0.date >= from && $0.date <= to })
        for r in (try? context.fetch(during)) ?? [] { r.sick = sick }
        try? context.save()
    }

    /// "Turn on sick day mode" on the prompt: starts it from that session.
    func acceptSickPrompt(_ session: PracticeSession) {
        sickPromptSession = nil
        SickDay.start(at: session.start)
        setSick(session, true)
    }

    /// Settings ▸ Delete all data: drops the open session and every stored
    /// model. Capture should already be stopped.
    func deleteAll() {
        start = nil; hz = []; noisyTicks = 0; scores = []; qualities = []; cells = [:]
        strain.endSession()
        noisySession = nil
        sickPromptSession = nil
        try? context.delete(model: GridCellCount.self)
        try? context.delete(model: PracticeSession.self)
        try? context.delete(model: Baseline.self)
        try? context.delete(model: ExerciseResult.self)
        try? context.delete(model: StrainEvent.self)
        try? context.delete(model: DriveSession.self)
        try? context.save()
        strain.stopForToday()
        strain.endRest()
        strain.setToday(0)
    }

    /// Deletes a saved session (swipe in History, or Delete on the noise prompt).
    func delete(_ session: PracticeSession) {
        if noisySession == session { noisySession = nil }
        if sickPromptSession == session { sickPromptSession = nil }
        context.delete(session)
        try? context.save()
        if start == nil { strain.setToday(practicedToday()) }
    }
}
