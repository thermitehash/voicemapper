import Foundation

/// Free download, a 14-day free trial, then a one-time unlock (iOS only;
/// Android stays paid up front). See `docs/PRICING.md`.
///
/// Both are App Store non-consumables, so they belong to the Apple ID and come
/// back after a reinstall or on a new iPhone. The trial is a $0 item named
/// "14-day Trial", the pattern App Review Guideline 3.1.1 allows for time-based
/// trials, and its start is the date Apple signed on that transaction, so
/// reinstalling or changing the phone's clock doesn't restart it.
///
/// No pressure: nothing counts down on screen, nothing renews, and History and
/// Settings stay open after the trial, so people keep their own data, can
/// delete it, and can find a therapist. A session that's running when the trial
/// ends is never cut short; the check happens only at launch and on return to
/// the app.
enum Access {
    static let trialDays = 14

    /// App Store Connect product IDs.
    static let trialProductID = "com.thrivestorm2.VoiceMapper.trial14"
    static let unlockProductID = "com.thrivestorm2.VoiceMapper.unlock"

    enum State: Equatable, Sendable {
        /// Set up and ready, but the trial hasn't been started.
        case notStarted
        /// Everything open until `ends`.
        case trial(ends: Date)
        /// Trial over, not unlocked: Live, Range and Exercises show the unlock screen.
        case trialEnded
        /// Bought (or restored). Everything open for good.
        case unlocked
        /// The App Store answered but doesn't offer the trial (for example the
        /// in-app purchases aren't approved yet). Nobody is locked out over a
        /// store problem: everything stays open until the trial can be started.
        case trialUnavailable

        /// Whether Live, Range and Exercises are open.
        var isOpen: Bool {
            switch self {
            case .trial, .unlocked, .trialUnavailable: true
            case .notStarted, .trialEnded: false
            }
        }
    }

    /// When a trial that began at `start` ends: the end of the 14th day after
    /// the start day, so it always lasts at least 14 full days.
    static func trialEnd(start: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: start)
        return calendar.date(byAdding: .day, value: trialDays + 1, to: day)!
    }

    /// `trialOffered` is false only when the App Store answered and the trial
    /// product wasn't in its answer (not when the network failed).
    static func state(unlocked: Bool, trialStart: Date?, trialOffered: Bool = true, now: Date = .now,
                      calendar: Calendar = .current) -> State {
        if unlocked { return .unlocked }
        guard let trialStart else { return trialOffered ? .notStarted : .trialUnavailable }
        let ends = trialEnd(start: trialStart, calendar: calendar)
        return now < ends ? .trial(ends: ends) : .trialEnded
    }

    // MARK: - Wording (neutral; no countdowns or urgency)

    /// Shown before the trial starts. Guideline 3.1.1 asks for the length, what
    /// closes afterwards and the later price, all before the trial begins.
    static func trialOffer(price: String) -> String {
        "Try everything free for \(trialDays) days. After that, Live, Range and Exercises need a one-time unlock (\(price)). History and Settings stay open either way. Nothing renews, and you're never charged unless you choose to unlock."
    }

    /// Shown when the trial is over. Plain facts, no urgency.
    static func trialEndedNote(price: String) -> String {
        "Your free trial is over. A one-time unlock (\(price)) keeps Live, Range and Exercises open for good. It isn't a subscription. Your history and settings stay here whether or not you unlock."
    }

    /// Settings row detail.
    static func statusText(_ state: State, calendar: Calendar = .current) -> String {
        switch state {
        case .notStarted: "Free trial not started"
        case .trial(let ends):
            // The last day of the trial, not a countdown.
            "Free trial, through \(calendar.date(byAdding: .day, value: -1, to: ends)!.formatted(date: .abbreviated, time: .omitted))"
        case .trialEnded: "Free trial over"
        case .unlocked: "Unlocked"
        case .trialUnavailable: "Free trial not available yet"
        }
    }
}
