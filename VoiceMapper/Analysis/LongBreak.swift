import Foundation

/// Long breaks (docs/LONG_BREAKS.md). After 3+ weeks away, the first two
/// practice days quietly ease back in: a longer warm-up, hold targets pulled
/// partway back towards the baseline, shorter holds and slightly stricter
/// strain limits. Nothing is shown about the gap: no welcome-back message,
/// no refresher prompt, no streaks. Trends draw a break as a gap in the line,
/// and progression never counts time away against the user.
///
/// Goal-neutral: everything eases towards the user's own baseline, the same
/// way for any goal, and readings are never changed.
enum LongBreak {
    /// Days between two practice days that count as a long break.
    static let gapDays = 21
    /// Practice days (including the first day back) that ease back in.
    static let easeInDays = 2
    /// Warm-up step lengths are multiplied by this while easing in.
    static let warmUpStretch = 1.5
    /// Hold lengths are multiplied by this while easing in (10 s → 7 s).
    static let holdShare = 0.7
    /// Share of the distance from the baseline note to a hold target that is
    /// pulled back while easing in.
    static let pullBack = 1.0 / 3.0

    // MARK: - When

    /// Whether today's practice eases back in. `practice` is every non-sick
    /// session start and exercise result date; `strainDates` the strain alerts.
    ///
    /// Today counts as a practice day whether or not anything is saved yet, so
    /// the answer stays the same all day. Day 1 back always eases in. Day 2
    /// eases in too unless day 1 went well (no strain alerts), so a good first
    /// day returns to normal early.
    static func easingIn(practice: [Date], strainDates: [Date], now: Date = .now,
                         calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        let days = Set(practice.map { calendar.startOfDay(for: $0) }).filter { $0 < today }.sorted() + [today]
        guard let back = days.indices.last(where: { $0 > 0 && isGap(from: days[$0 - 1], to: days[$0], calendar) })
        else { return false }
        let dayNumber = days.count - back  // 1 on the first day back
        if dayNumber == 1 { return true }
        guard dayNumber <= easeInDays else { return false }
        let firstDay = days[back]
        let wentWell = !strainDates.contains { calendar.startOfDay(for: $0) == firstDay }
        return !wentWell
    }

    /// The same from the stored models. Sick-day sessions and exercises don't
    /// count as practice, and nothing eases while sick day mode is on (it's
    /// gentler already).
    static func easingIn(sessions: [PracticeSession], results: [ExerciseResult], strainDates: [Date],
                         sickSince: Double, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard !SickDay.isOn(sickSince) else { return false }
        let practice = sessions.filter { !$0.sick }.map(\.start) + results.filter { !$0.sick }.map(\.date)
        return easingIn(practice: practice, strainDates: strainDates, now: now, calendar: calendar)
    }

    static func isGap(from earlier: Date, to later: Date, _ calendar: Calendar = .current) -> Bool {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: earlier),
                                           to: calendar.startOfDay(for: later)).day ?? 0
        return days >= gapDays
    }

    // MARK: - What changes

    /// The exercise as run while easing in: a longer warm-up and shorter holds.
    /// Other exercises are unchanged.
    static func eased(_ exercise: Exercise) -> Exercise {
        var e = exercise
        switch exercise.kind {
        case .guided(let steps) where exercise.isWarmUp:
            e.kind = .guided(steps.map { Exercise.Step(text: $0.text, seconds: ($0.seconds * warmUpStretch / 5).rounded() * 5) })
        case .hold(let seconds, let reps):
            let shorter = (seconds * holdShare).rounded()
            e.kind = .hold(seconds: shorter, reps: reps)
            e.summary = exercise.summary.replacingOccurrences(of: "\(Int(seconds)) seconds", with: "\(Int(shorter)) seconds")
        default:
            break
        }
        return e
    }

    /// A hold target pulled a third of the way back towards the baseline note.
    /// Works the same in either direction; unchanged without a baseline.
    static func easedTarget(_ midi: Int, baselineHz: Double?) -> Int {
        guard let baselineHz else { return midi }
        let base = Note(frequency: baselineHz).midi
        return midi - Int((Double(midi - base) * pullBack).rounded())
    }

    // MARK: - Trends

    /// For charts: a segment number for each date (sorted ascending), starting
    /// a new segment after each long break so the line shows a gap there
    /// instead of a slope across the time away.
    static func segments(_ sortedDates: [Date], calendar: Calendar = .current) -> [Int] {
        var segment = 0
        return sortedDates.indices.map { i in
            if i > 0, isGap(from: sortedDates[i - 1], to: sortedDates[i], calendar) { segment += 1 }
            return segment
        }
    }
}
