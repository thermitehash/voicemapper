import Foundation

/// Sick day mode (S20, docs/SICK_DAYS.md). For colds, sore throats and
/// congestion: the plan switches to one gentle exercise with no pitch
/// targets, the daily cap drops, and sessions and exercises done while it's on
/// are tagged `sick` so they stay out of trends and progression.
///
/// Not diagnostic. The app only ever suggests it (`suggests`); the user turns
/// it on and off. Goal-neutral: the prompt looks at clarity and steadiness
/// against the user's own baseline, never at pitch, because a lower or higher
/// pitch than the baseline is what some goals aim for.
enum SickDay {
    /// When sick day mode began (seconds since 1970); 0 = off.
    static let sinceKey = "sickday.since"
    /// Start of the last day the "under the weather?" prompt showed (seconds since 1970).
    static let promptedKey = "sickday.promptedDay"

    /// Daily cap while sick, in minutes (or the user's own cap if lower).
    static let capMinutes = 10
    /// After this many days in sick day mode the banner suggests seeing a doctor.
    static let longIllnessDays = 14
    /// Hoarseness lasting longer than this should be checked (Stachler et al. 2018).
    static let hoarsenessWeeks = 4
    /// Voiced seconds a session needs before it can prompt.
    static let promptMinimumVoiced = 30.0
    /// Sessions noisier than this never prompt: noise lowers clarity too.
    static let promptMaxNoisyShare = 0.3
    /// The usual range comes from sessions in this many days before falling ill.
    static let usualRangeDays = 30
    static let usualRangeMinimumSessions = 3
    /// Semitones of slack at each end before a note counts as not reached.
    static let rangeTolerance = 1
    /// Voiced seconds the back-to-baseline check needs for a result.
    static let checkMinimumVoiced = 10.0

    static func isOn(_ since: Double) -> Bool { since > 0 }

    static func start(at date: Date = .now, defaults: UserDefaults = .standard) {
        defaults.set(date.timeIntervalSince1970, forKey: sinceKey)
    }

    static func end(defaults: UserDefaults = .standard) {
        defaults.set(0.0, forKey: sinceKey)
    }

    static func isOnNow(defaults: UserDefaults = .standard) -> Bool {
        isOn(defaults.double(forKey: sinceKey))
    }

    /// The daily cap to use: the sick-day cap while it's on, else the user's own.
    static func cap(normal: Int, since: Double) -> Int {
        isOn(since) ? min(normal, capMinutes) : normal
    }

    /// Day number in sick day mode: 1 on the day it was turned on.
    static func day(since: Date, now: Date = .now, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: since),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return max(1, days + 1)
    }

    /// Today's plan while sick: the gentle sick-day exercise only, no warm-up
    /// drills, no stage work and no pitch targets.
    static func plan(remainingMinutes: Int) -> Progression.Plan {
        guard let gentle = Exercise.with(id: Exercise.sickDayID) else { return Progression.Plan(items: [], trimmed: false) }
        guard gentle.minutes <= remainingMinutes else { return Progression.Plan(items: [], trimmed: true) }
        return Progression.Plan(items: [Progression.PlanItem(exercise: gentle, role: .stage)], trimmed: false)
    }

    // MARK: - "Under the weather?" prompt

    /// Ways a whole session's voice quality sits well off the baseline. Uses
    /// StrainGuard's thresholds, applied to session medians.
    static func roughReasons(_ s: QualitySummary, baseline b: QualitySummary) -> [String] {
        var reasons: [String] = []
        if s.hnr < b.hnr - 4 || s.cpp < b.cpp - 4 { reasons.append("less clear") }
        if let j = s.jitter, let r = b.jitter, j > max(1.6 * r, r + 0.5) { reasons.append("less steady in pitch") }
        if let sh = s.shimmer, let r = b.shimmer, sh > max(1.5 * r, r + 2) { reasons.append("less steady in loudness") }
        return reasons
    }

    /// Whether a just-saved session should ask "Is your voice under the
    /// weather?". Only asks: the user decides. Needs a baseline, enough quiet
    /// voiced time, two or more quality measures off, and no prompt yet today.
    static func suggests(session: QualitySummary?, voicedSeconds: Double, noisyShare: Double?,
                         baseline: QualitySummary?, sickSince: Double, lastPromptDay: Double,
                         now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard !isOn(sickSince), let session, let baseline,
              voicedSeconds >= promptMinimumVoiced, (noisyShare ?? 0) < promptMaxNoisyShare else { return false }
        guard calendar.startOfDay(for: now).timeIntervalSince1970 > lastPromptDay else { return false }
        return roughReasons(session, baseline: baseline).count >= 2
    }

    // MARK: - Back-to-baseline check

    /// Steps of the check, done when the user feels better.
    static let checkSteps: [Exercise.Step] = [
        Exercise.Step(text: "Hum or say \"ah\" on an easy, comfortable note. Keep it quiet.", seconds: 15),
        Exercise.Step(text: "Slide slowly on \"ng\" from your lowest easy note up to your highest easy note, then back down.", seconds: 20),
        Exercise.Step(text: "Once more: low to high and back. Don't push for notes that aren't there today.", seconds: 20),
    ]

    /// The user's usual practice range before falling ill: the median p10 and
    /// median p90 pitch (Hz) of non-sick sessions in the 30 days before `before`.
    /// Nil with fewer than 3 such sessions.
    static func usualRange(_ sessions: [PracticeSession], before: Date,
                           calendar: Calendar = .current) -> (low: Double, high: Double)? {
        let from = calendar.date(byAdding: .day, value: -usualRangeDays, to: before)!
        let usual = sessions.filter { !$0.sick && $0.start >= from && $0.start < before }
        guard usual.count >= usualRangeMinimumSessions,
              let low = median(usual.map(\.p10Hz)), let high = median(usual.map(\.p90Hz)) else { return nil }
        return (low, high)
    }

    struct Recovery: Equatable {
        /// Lowest and highest notes reached in the check (5th and 95th percentile).
        let lowMidi: Int
        let highMidi: Int
        /// The usual practice range before falling ill, if known.
        let usualLowMidi: Int?
        let usualHighMidi: Int?
        /// Semitones of the usual range not reached at each end (0 = reached).
        let missingBelow: Int
        let missingAbove: Int
        /// Clarity and steadiness back near the baseline; nil without a baseline.
        let qualityBack: Bool?

        /// Nil when there's no usual range to compare with.
        var rangeBack: Bool? { usualLowMidi == nil ? nil : missingBelow == 0 && missingAbove == 0 }
        /// Nothing measured says the voice is still affected.
        var looksBack: Bool { rangeBack != false && qualityBack != false }
    }

    /// Compares the check against the usual range and the baseline quality.
    /// Both ends of the range are treated alike. Nil with too little voice.
    static func recovery(pitchHz: [Double], tick: Double, quality: QualitySummary?, baseline: QualitySummary?,
                         usual: (low: Double, high: Double)?) -> Recovery? {
        guard Double(pitchHz.count) * tick >= checkMinimumVoiced,
              let lo = percentile(pitchHz, 0.05), let hi = percentile(pitchHz, 0.95) else { return nil }
        let low = Note(frequency: lo).midi, high = Note(frequency: hi).midi
        let usualLow = usual.map { Note(frequency: $0.low).midi }
        let usualHigh = usual.map { Note(frequency: $0.high).midi }
        let below = usualLow.map { max(0, low - $0 - rangeTolerance) } ?? 0
        let above = usualHigh.map { max(0, $0 - high - rangeTolerance) } ?? 0
        var qualityBack: Bool?
        if let quality, let baseline { qualityBack = roughReasons(quality, baseline: baseline).isEmpty }
        return Recovery(lowMidi: low, highMidi: high, usualLowMidi: usualLow, usualHighMidi: usualHigh,
                        missingBelow: below, missingAbove: above, qualityBack: qualityBack)
    }

    /// Plain-language result lines for the check.
    static func summary(_ r: Recovery) -> [String] {
        var lines = ["Today you reached \(Note(midi: r.lowMidi).name) to \(Note(midi: r.highMidi).name)."]
        if let ul = r.usualLowMidi, let uh = r.usualHighMidi {
            let usual = "\(Note(midi: ul).name) to \(Note(midi: uh).name)"
            switch (r.missingBelow, r.missingAbove) {
            case (0, 0): lines.append("Your usual practice range (\(usual)) is within reach again.")
            case (let b, 0): lines.append("About \(b) semitone\(b == 1 ? "" : "s") at the bottom of your usual practice range (\(usual)) isn't there yet.")
            case (0, let a): lines.append("About \(a) semitone\(a == 1 ? "" : "s") at the top of your usual practice range (\(usual)) isn't there yet.")
            case (let b, let a): lines.append("Your usual practice range (\(usual)) isn't all there yet: about \(b) semitone\(b == 1 ? "" : "s") missing at the bottom and \(a) at the top.")
            }
        } else {
            lines.append("There weren't enough sessions from before you were unwell to compare your range with.")
        }
        switch r.qualityBack {
        case true?: lines.append("Clarity and steadiness are close to your baseline.")
        case false?: lines.append("Your voice still sounds less clear or steady than your baseline.")
        case nil: lines.append("Record a baseline in Settings to compare clarity next time.")
        }
        lines.append(r.looksBack
            ? "Ease back in: keep the first day or two short, and stop if anything feels scratchy."
            : "Give it a few more days of gentle practice before going back to your usual plan.")
        return lines
    }
}
