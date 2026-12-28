import Foundation

/// Drive practice (docs/DRIVE_PRACTICE.md): the daily exercises as a spoken,
/// listen-and-repeat session that plays through the car with the mic off.
/// This file holds the scripts and the rules; `DrivePlayer` plays them.
///
/// Rules: nothing needs eyes, hands or a decision; nothing is scored; only
/// exercises already done on the phone; no goal, note name or gender word is
/// ever spoken or shown, because passengers can hear and see it.
enum DrivePractice {
    enum Cue: Equatable, Sendable {
        /// Spoken instruction. Written in British spelling like the rest of the
        /// copy, so the player respells it for the region before speaking.
        case say(String)
        /// A steady practice tone.
        case tone(midi: Int, seconds: Double)
        /// A tone sliding smoothly through the notes.
        case glide([Int], seconds: Double)
        /// Quiet time to practise in.
        case wait(Double)

        /// Playing time. Speech is an estimate: about 2.3 words a second at the
        /// player's slightly slow rate, plus a short breath.
        var seconds: Double {
            switch self {
            case .say(let text): Double(text.split(separator: " ").count) / 2.3 + 0.5
            case .tone(_, let s), .glide(_, let s), .wait(let s): s
            }
        }
    }

    struct Segment: Identifiable, Equatable, Sendable {
        let id: String
        /// Shown on the car's screen, so it stays neutral.
        let title: String
        let cues: [Cue]
        /// The exercise it ticks off when played to the end; nil for the opening line.
        var exerciseID: String?
        var seconds: Double { cues.reduce(0) { $0 + $1.seconds } }
    }

    struct Session: Equatable, Sendable {
        let segments: [Segment]
        /// Most it should run, in seconds.
        let limit: Double
        var seconds: Double { segments.reduce(0) { $0 + $1.seconds } }
        var minutes: Int { max(1, Int((seconds / 60).rounded(.up))) }
    }

    enum Length: Int, CaseIterable, Identifiable, Sendable {
        case short = 5, full = 10
        var id: Int { rawValue }
    }

    enum Availability: Equatable, Sendable {
        /// The lengths that fit what's left of the daily cap.
        case ready([Length])
        /// The warm-up and cool-down haven't both been done on the phone yet.
        case needsPhoneFirst
        case sickDay
        case resting
        case capReached
        case locked

        /// Why it can't start. Neutral: Siri may read it aloud in the car.
        var message: String? {
            switch self {
            case .ready: nil
            case .needsPhoneFirst: "Do the warm-up and cool-down once on your iPhone first. After that, drive practice is ready."
            case .sickDay: "Drive practice is off during sick day mode."
            case .resting: "You're on a rest break. Drive practice will be ready when it's over."
            case .capReached: "You've done enough practice for today. Rest is part of training."
            case .locked: "Drive practice isn't open right now. Check VoiceMapper on your iPhone when you're parked."
            }
        }
    }

    /// What the session is built from.
    struct Input {
        var stage: Stage
        /// Exercises finished on the phone at least once with real voice and no strain.
        var donePhone: Set<String>
        /// Ticked off today: these go to the back of the queue.
        var doneToday: Set<String> = []
        /// The user's own comfortable note, from the baseline. Nil: no tones.
        var baselineHz: Double?
        /// The last hold target passed on the phone.
        var passedHoldMidi: Int?
        var remainingMinutes: Int
        var sick = false
        var resting = false
        var isOpen = true
        /// First days back after a long break (docs/LONG_BREAKS.md): short
        /// sessions only, with nothing said about why.
        var easingIn = false
        var now = Date.now
        var calendar = Calendar.current
    }

    /// Longer than the plan by this much before the session heads for the cool-down.
    static let slack = 60.0
    /// Seconds of each hold. Shorter than on the phone, where the app can watch for strain.
    static let holdSeconds = 5.0
    static let holdReps = 3

    /// Exercises that never run in the car: the weight drill is easy to press or
    /// squeeze with no strain watch, reading needs eyes, sick days need a straw.
    static let excluded: Set<String> = ["weight", Exercise.readingID, Exercise.sickDayID]
    /// Resonance drills are learned with a score to watch, so in the car
    /// they're review only: from stage 4.
    static let reviewOnly: Set<String> = ["forwardback", "vowels"]

    // MARK: - Rules

    static func availability(_ i: Input) -> Availability {
        guard i.isOpen else { return .locked }
        if i.sick { return .sickDay }
        if i.resting { return .resting }
        let lengths = Length.allCases.filter { $0.rawValue <= i.remainingMinutes && (!i.easingIn || $0 == .short) }
        guard !lengths.isEmpty else { return .capReached }
        guard i.donePhone.isSuperset(of: [Exercise.warmUpID, Exercise.coolDownID]) else { return .needsPhoneFirst }
        return .ready(lengths)
    }

    static func canDrive(_ id: String, _ i: Input) -> Bool {
        guard !excluded.contains(id), i.donePhone.contains(id) else { return false }
        if reviewOnly.contains(id) { return i.stage.rawValue > Stage.resonance.rawValue }
        if id == Exercise.holdID { return i.passedHoldMidi != nil }
        return true
    }

    /// Opening line → warm-up → today's exercises that work in the car →
    /// cool-down, kept inside `length`. Today's plan comes first, then earlier
    /// exercises, with anything already done today last.
    static func session(_ i: Input, length: Length) -> Session {
        let limit = Double(length.rawValue) * 60
        let start = [opening, warmUp], end = coolDown
        var left = limit - start.reduce(0) { $0 + $1.seconds } - end.seconds

        let plan = Progression.plan(stage: i.stage, remainingMinutes: 60, on: i.now, calendar: i.calendar)
            .items.map(\.exercise)
        let earlier = Exercise.all.filter { ($0.stages.min() ?? 99) <= i.stage.rawValue && !plan.contains($0) }
        let queue = (plan + earlier).filter { !$0.isWarmUp && !$0.isCoolDown && canDrive($0.id, i) }
        let ordered = queue.filter { !i.doneToday.contains($0.id) } + queue.filter { i.doneToday.contains($0.id) }

        var core: [Segment] = []
        for exercise in ordered {
            guard let s = segment(for: exercise.id, i), s.seconds <= left else { continue }
            core.append(s)
            left -= s.seconds
        }
        return Session(segments: start + core + [end], limit: limit)
    }

    /// Where to go after segment `index`. Pauses and repeats can stretch a
    /// session, so once the next exercise no longer fits, it goes to the cool-down.
    static func next(after index: Int, in session: Session, played: Double) -> Int {
        let next = index + 1, last = session.segments.count - 1
        guard next < last else { return next }
        let needed = session.segments[next].seconds + session.segments[last].seconds
        return played + needed > session.limit + slack ? last : next
    }

    /// Where to pick up after a pause: the instruction that was playing, or
    /// the one before the quiet gap, so the driver hears what to do again.
    static func resumeIndex(cues: [Cue], at index: Int) -> Int {
        guard !cues.isEmpty else { return 0 }
        let at = min(max(index, 0), cues.count - 1)
        return cues[...at].lastIndex { if case .say = $0 { true } else { false } } ?? 0
    }

    // MARK: - Scripts

    static let opening = Segment(id: "opening", title: "Drive practice", cues: [
        .say("Drive practice. Keep your eyes on the road, and skip anything, any time."),
        .say("Stay at a comfortable volume. If you'd have to raise your voice over the car, just listen. Stop if anything hurts or feels scratchy."),
    ])

    static let warmUp = Segment(id: Exercise.warmUpID, title: "Warm-up", cues: [
        .say("Let's warm up. Take an easy breath in, then let it out on a soft s sound. Do that a few times."),
        .wait(16),
        .say("Now hum on any comfortable note, with your lips lightly closed. Breathe whenever you like."),
        .wait(18),
        .say("Next, lip trills. Blow through loose lips so they flutter, and add a little voice. A hum is fine instead."),
        .wait(18),
        .say("Slide that trill or hum gently up and down. Stay comfortable, and don't push at the top."),
        .wait(20),
    ], exerciseID: Exercise.warmUpID)

    static let coolDown = Segment(id: Exercise.coolDownID, title: "Cool-down", cues: [
        .say("Time to cool down. Hum gently on a low, comfortable note and let it slide downward."),
        .wait(18),
        .say("Now lip trills, or hums, from a middle note down to a low one."),
        .wait(18),
        .say("Say a few words in your relaxed, natural voice."),
        .wait(8),
        .say("That's drive practice done. Rest your voice, and have some water when you're parked."),
    ], exerciseID: Exercise.coolDownID)

    /// The car version of an exercise, or nil if it has none.
    static func segment(for id: String, _ i: Input) -> Segment? {
        guard canDrive(id, i) else { return nil }
        switch id {
        case "hums":
            return Segment(id: id, title: "Easy hums", cues: joined([
                .say("Easy hums into words. Hum, as if agreeing with someone. Notice the buzz on your lips."),
                .wait(12),
                .say("Now start each word with that hum. Copy the words, not my voice."),
            ], listenAndRepeat(["many", "money", "morning", "mellow"], gap: 4),
               [.say("And short phrases, with the same easy buzz.")],
               listenAndRepeat(["my mum", "more milk", "may I"], gap: 4)), exerciseID: id)
        case "slides":
            return Segment(id: id, title: "Slides", cues: slides(i), exerciseID: id)
        case Exercise.holdID:
            guard let note = holdNote(i) else { return nil }
            let rounds = (0..<holdReps).flatMap { rep -> [Cue] in
                [.say(rep == 0 ? "Listen to the note first." : "Again. Listen."),
                 .tone(midi: note, seconds: 3),
                 .say("Your turn."),
                 .wait(holdSeconds + 1),
                 .say("And relax."),
                 .wait(4)]
            }
            return Segment(id: id, title: "Match the note", cues: joined([
                .say("Match the note. You'll hear a note, then hum or sing it for about five seconds. If it feels tight, pick an easier one."),
            ], rounds), exerciseID: id)
        case "phrases":
            return Segment(id: id, title: "Words and phrases", cues: joined([
                .say("Words and phrases. Repeat each one in the voice you're practising. Copy the words, not my voice."),
            ], listenAndRepeat(["hi", "yes", "no", "thanks"], gap: 3.5),
               [.say("Now a little longer.")],
               listenAndRepeat(["good morning", "see you soon", "how are you?", "I'll have a coffee, please"], gap: 4.5)),
               exerciseID: id)
        case Exercise.intonationID:
            return Segment(id: id, title: "Intonation", cues: [
                .say("Intonation. Say the word really, as a question, letting it rise."),
                .wait(5),
                .say("Now as a statement, letting it fall."),
                .wait(5),
                .say("Now surprised, up and then down."),
                .wait(5),
                .say("Say, it's a lovely day. Keep it quite flat."),
                .wait(5),
                .say("The same words, with more movement. Use the amount that feels like you."),
                .wait(6),
                .say("Ask, are you coming tonight? Let the end rise."),
                .wait(5),
                .say("And answer, I'm coming tonight. Let it fall."),
                .wait(6),
            ], exerciseID: id)
        case "forwardback":
            return Segment(id: id, title: "Tongue and lip shapes", cues: joined([
                .say("Tongue and lip shapes. Hold an ee, as in see, with your tongue high and forward."),
                .wait(8),
                .say("Now a deep oo, as in moon, with your tongue back and your lips rounded."),
                .wait(8),
                .say("Glide slowly between the two on one note. Breathe whenever you like."),
                .wait(14),
                .say("Now pick the shape you're aiming for, and keep it on these words."),
            ], listenAndRepeat(["he", "hey", "hi"], gap: 4)), exerciseID: id)
        case "vowels":
            return Segment(id: id, title: "Vowels", cues: [
                .say("Vowels. On a comfortable note, hold an ee, as in see. Keep it steady."),
                .wait(8),
                .say("Same note, now ah, as in father. Keep the same space in your mouth."),
                .wait(8),
                .say("Back to ee."),
                .wait(7),
                .say("And ah again."),
                .wait(7),
                .say("Now glide slowly between them on one breath."),
                .wait(12),
            ], exerciseID: id)
        default:
            return nil
        }
    }

    /// The note to match: already passed on the phone, pulled back a little on
    /// the first days after a long break.
    static func holdNote(_ i: Input) -> Int? {
        guard let note = i.passedHoldMidi else { return nil }
        return i.easingIn ? LongBreak.easedTarget(note, baselineHz: i.baselineHz) : note
    }

    /// Slides go the same distance above and below the user's own note,
    /// whatever their goal.
    static let slideSpan = 4

    private static func slides(_ i: Input) -> [Cue] {
        let intro = Cue.say("Slides, on the n g sound from the end of sing. Go slowly, and stay where it's easy.")
        guard let hz = i.baselineHz else {
            return [intro, .say("Slide up a little and back down."), .wait(14),
                    .say("Now down a little and back up."), .wait(14),
                    .say("Once more, any way you like."), .wait(14)]
        }
        let mid = Note(frequency: hz).midi
        return [intro,
                .say("Listen."), .glide([mid, mid + slideSpan, mid], seconds: 5), .say("Your turn."), .wait(11),
                .say("Listen."), .glide([mid, mid - slideSpan, mid], seconds: 5), .say("Your turn."), .wait(11),
                .say("Once more, any way you like."), .wait(12)]
    }

    private static func joined(_ parts: [Cue]...) -> [Cue] { parts.flatMap { $0 } }

    private static func listenAndRepeat(_ phrases: [String], gap: Double) -> [Cue] {
        phrases.flatMap { phrase -> [Cue] in [.say(phrase), .wait(gap)] }
    }
}
