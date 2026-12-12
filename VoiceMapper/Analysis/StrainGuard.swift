import Foundation
import Observation

/// Heuristic strain watch and daily practice cap. See docs/PLAN.md §5.
/// Not diagnostic: it compares the user against their own reference (the
/// baseline, else the first minute of the session) and suggests rest.
/// Fed 5×/second by `SessionRecorder`.
@MainActor
@Observable
final class StrainGuard {
    enum Health: Equatable {
        /// Not capturing.
        case unknown
        /// Capturing, but not enough voice yet to compare against the
        /// reference (~10 s with a baseline, ~40 s without).
        case learning
        /// Background noise is too loud to judge.
        case noisy
        case steady
        /// One measure is off its reference.
        case watch
        /// Two or more measures are off: signs of strain.
        case strain
    }

    enum Alert: Equatable {
        case strain(reasons: [String])
        case dailyCap(minutes: Int)
    }

    static let alertsKey = "safety.strainAlerts"
    static let capKey = "safety.dailyCapMinutes"
    static let defaultCapMinutes = 30
    static let restLength: TimeInterval = 5 * 60
    /// No new strain alert this soon after the last one.
    static let cooldown: TimeInterval = 5 * 60
    /// "5 more minutes" on the cap alert.
    static let capExtension = 5
    /// How far above the top of the pitch goal the sustained-high limit sits,
    /// in semitones, when the goal reaches past an octave above the baseline.
    static let goalHeadroom = 2

    // Each rule looks back over a wall-clock window and needs a minimum of
    // voiced time inside it (speech is only ~50% voiced).
    private static let healthWindow = 30.0
    private static let healthMinimum = 10.0
    private static let rangeWindow = 60.0
    private static let rangeMinimum = 25.0
    private static let rangeShare = 0.75
    private static let loudWindow = 30.0
    private static let loudMinimum = 12.0
    /// Seconds of session voice used as the reference when there's no baseline.
    private static let sessionReferenceLength = 60.0
    private static let sessionReferenceMinimum = 30.0

    /// Thresholds for the health and loudness rules. `easingIn` is slightly
    /// stricter, for the first practice days after a long break
    /// (docs/LONG_BREAKS.md). Same for every goal.
    struct Limits: Equatable, Sendable {
        /// dB drop in HNR or CPP.
        var clarityDrop: Double
        var jitterRatio: Double
        var jitterMargin: Double
        var shimmerRatio: Double
        var shimmerMargin: Double
        /// dB above the reference level.
        var loudMargin: Double
        /// dBFS without a reference.
        var loudCeiling: Double

        static let normal = Limits(clarityDrop: 4, jitterRatio: 1.6, jitterMargin: 0.5,
                                   shimmerRatio: 1.5, shimmerMargin: 2, loudMargin: 10, loudCeiling: -14)
        static let easingIn = Limits(clarityDrop: 3, jitterRatio: 1.4, jitterMargin: 0.4,
                                     shimmerRatio: 1.35, shimmerMargin: 1.5, loudMargin: 8, loudCeiling: -16)
    }

    private(set) var health: Health = .unknown
    private var limits = Limits.normal
    var alert: Alert?
    private(set) var restUntil: Date?
    /// Practice (capture) time today, including the open session.
    private(set) var todaySeconds = 0.0
    /// Counts every tick on which a strain rule fired, including ticks when no
    /// alert could show (cooldown, or an alert already up). An exercise
    /// compares it before and after, so a pass means no strain was seen.
    private(set) var strainSignals = 0

    /// The user's cap, or the shorter sick-day cap while sick day mode is on.
    var capMinutes: Int {
        let v = UserDefaults.standard.integer(forKey: Self.capKey)
        return SickDay.cap(normal: v > 0 ? v : Self.defaultCapMinutes,
                           since: UserDefaults.standard.double(forKey: SickDay.sinceKey))
    }

    private var alertsEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.alertsKey) as? Bool ?? true
    }

    private struct Sample {
        let time: Date
        let hz: Double
        let quality: VoiceQuality?
    }

    private var samples: [Sample] = []
    private var baseline: QualitySummary?
    private var topHz: Double?
    private var sessionReference: [VoiceQuality] = []
    private var cooldownUntil: Date?
    private var extraMinutes = 0
    private var day = Calendar.current.startOfDay(for: .now)

    /// Top of the comfortable range for the sustained-high rule: an octave
    /// above the baseline median, or `goalHeadroom` semitones above the top of
    /// the pitch goal when that is higher, so practising at the goal isn't
    /// flagged. Applies the same way to any goal. Nil without a baseline.
    static func comfortableTop(baselineHz: Double?, goal: GoalRange?) -> Double? {
        guard let baselineHz else { return nil }
        let octave = baselineHz * 2
        guard let goal else { return octave }
        return max(octave, Note(midi: goal.high + goalHeadroom).frequency)
    }

    /// Called when capture starts. `topHz` is the top of the comfortable range
    /// (`comfortableTop`), nil without a baseline.
    func beginSession(priorToday: Double, baseline: QualitySummary?, topHz: Double?, limits: Limits = .normal) {
        rollDay()
        self.limits = limits
        todaySeconds = priorToday
        self.baseline = baseline
        self.topHz = topHz
        samples = []
        sessionReference = []
        health = .learning
    }

    /// Sets today's total while idle (launch, after a session is saved).
    func setToday(_ seconds: Double) {
        rollDay()
        todaySeconds = seconds
    }

    func endSession() {
        samples = []
        health = .unknown
    }

    /// `quality` should be nil while `noisy`: noise lowers clarity and raises
    /// level, which would look like strain.
    func observe(tick: Double, pitch: Double?, quality: VoiceQuality?, noisy: Bool = false, now: Date = .now) {
        rollDay()
        todaySeconds += tick
        if alert == nil, todaySeconds >= Double(capMinutes + extraMinutes) * 60 {
            alert = .dailyCap(minutes: capMinutes)
        }
        // Pauses between words keep the last status rather than flickering.
        guard let pitch else { return }

        samples.append(Sample(time: now, hz: pitch, quality: quality))
        let oldest = now.addingTimeInterval(-Self.rangeWindow * 2)
        if let first = samples.firstIndex(where: { $0.time >= oldest }), first > 0 {
            samples.removeFirst(first)
        }
        if baseline == nil, let quality,
           Double(sessionReference.count) * tick < Self.sessionReferenceLength {
            sessionReference.append(quality)
        }

        let reasons = healthReasons(tick: tick)
        health = noisy ? .noisy
            : reasons.map { $0.count >= 2 ? .strain : $0.isEmpty ? .steady : .watch } ?? .learning

        guard alertsEnabled else { return }
        var triggers = (reasons?.count ?? 0) >= 2 ? reasons! : []
        if sustainedHigh(tick: tick) { triggers.append("a long stretch at the top of your range") }
        if sustainedLoud(tick: tick) { triggers.append("speaking loudly for a while") }
        guard !triggers.isEmpty else { return }
        strainSignals += 1
        guard alert == nil, now >= (cooldownUntil ?? .distantPast) else { return }
        alert = .strain(reasons: triggers)
        cooldownUntil = now.addingTimeInterval(Self.cooldown)
        samples = []
    }

    // MARK: - Actions

    /// Starts a 5-minute rest. The caller stops capture.
    func rest() {
        alert = nil
        restUntil = .now.addingTimeInterval(Self.restLength)
    }

    func endRest() { restUntil = nil }

    /// "5 more minutes" on the cap alert gives 5 minutes from now, even if
    /// practice has run on past the cap while the alert was showing.
    func dismiss() {
        if case .dailyCap = alert {
            let usedPastCap = Int((todaySeconds / 60).rounded(.up)) - capMinutes
            extraMinutes = max(extraMinutes, usedPastCap) + Self.capExtension
        }
        alert = nil
    }

    /// "Stop for today" on the cap alert. The caller stops capture; the alert
    /// returns if capture starts again today.
    func stopForToday() { alert = nil }

    // MARK: - Rules

    private var reference: QualitySummary? {
        if let baseline { return baseline }
        guard Double(sessionReference.count) * 0.2 >= Self.sessionReferenceMinimum else { return nil }
        return QualitySummary(sessionReference)
    }

    /// Health measures that have moved past their reference over the last
    /// 30 s. Nil until there's a reference and enough voice.
    private func healthReasons(tick: Double) -> [String]? {
        guard let ref = reference else { return nil }
        let recent = voiced(within: Self.healthWindow).compactMap(\.quality)
        guard Double(recent.count) * tick >= Self.healthMinimum,
              let now = VoiceQuality.median(of: recent) else { return nil }
        var reasons: [String] = []
        let l = limits
        if now.hnr < ref.hnr - l.clarityDrop || now.cpp < ref.cpp - l.clarityDrop {
            reasons.append("a less clear, noisier tone")
        }
        if let j = now.jitter, let r = ref.jitter, j > max(l.jitterRatio * r, r + l.jitterMargin) {
            reasons.append("less steady pitch")
        }
        if let s = now.shimmer, let r = ref.shimmer, s > max(l.shimmerRatio * r, r + l.shimmerMargin) {
            reasons.append("less steady loudness")
        }
        return reasons
    }

    private func sustainedHigh(tick: Double) -> Bool {
        guard let topHz else { return false }
        let recent = voiced(within: Self.rangeWindow)
        guard Double(recent.count) * tick >= Self.rangeMinimum else { return false }
        let high = recent.filter { $0.hz >= topHz }.count
        return Double(high) >= Self.rangeShare * Double(recent.count)
    }

    /// Louder than the reference by 10 dB, or (with no reference) above
    /// −14 dBFS, which is close to shouting into the iPhone mic (8 dB and
    /// −16 dBFS while easing in after a long break).
    private func sustainedLoud(tick: Double) -> Bool {
        let levels = voiced(within: Self.loudWindow).compactMap(\.quality?.level)
        guard Double(levels.count) * tick >= Self.loudMinimum, let level = median(levels) else { return false }
        let limit = reference.map { $0.level + limits.loudMargin } ?? limits.loudCeiling
        return level > limit
    }

    private func voiced(within seconds: Double) -> ArraySlice<Sample> {
        let cutoff = (samples.last?.time ?? .now).addingTimeInterval(-seconds)
        let first = samples.firstIndex { $0.time >= cutoff } ?? samples.endIndex
        return samples[first...]
    }

    private func rollDay() {
        let today = Calendar.current.startOfDay(for: .now)
        guard today != day else { return }
        day = today
        todaySeconds = 0
        extraMinutes = 0
    }
}
