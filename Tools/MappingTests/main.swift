// Mapping-layer tests (S15). Compiles the app's Analysis/ and Store/Models
// code for macOS and checks it against known values. Run:
//
//   Tools/MappingTests/run.sh        exits 1 on any failure
//
// These measure whether the mapping is right (Hz → note, zones, goals,
// scores, bins, strain rules, progression), not just that the code runs.

import Foundation

// MARK: - Harness

@MainActor final class Results {
    static let shared = Results()
    var count = 0
    var failures: [String] = []
    var group = ""
}

@MainActor func group(_ name: String) {
    Results.shared.group = name
    print("· \(name)")
}

@MainActor func expect(_ ok: Bool, _ message: @autoclosure () -> String) {
    Results.shared.count += 1
    if !ok { Results.shared.failures.append("[\(Results.shared.group)] \(message())") }
}

@MainActor func near(_ a: Double?, _ b: Double, _ tolerance: Double, _ label: String) {
    guard let a else { expect(false, "\(label): nil, expected \(b)"); return }
    expect(abs(a - b) <= tolerance, "\(label): \(a), expected \(b) ± \(tolerance)")
}

let calendar = Calendar.current
let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 18))!
func daysAgo(_ n: Int, hour: Int = 18) -> Date {
    let d = calendar.date(byAdding: .day, value: -n, to: now)!
    return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d)!
}

// MARK: - Note

@MainActor func testNote() {
    group("Note Hz ↔ MIDI ↔ name")
    expect(Note(frequency: 440).midi == 69, "440 Hz → MIDI 69")
    expect(Note(midi: 69).name == "A4", "MIDI 69 → A4")
    near(Note(midi: 69).frequency, 440, 1e-9, "A4 Hz")
    near(Note(midi: 60).frequency, 261.63, 0.005, "C4 Hz")
    expect(Note(midi: 60).name == "C4", "MIDI 60 → C4")
    expect(Note(midi: 61).name == "C♯4", "MIDI 61 → C♯4")
    expect(Note(midi: 59).name == "B3", "MIDI 59 → B3")
    expect(Note(midi: 21).name == "A0", "MIDI 21 → A0")
    for m in 24...96 {
        expect(Note(frequency: Note(midi: m).frequency).midi == m, "round trip MIDI \(m)")
    }
    // Rounding to the nearest semitone: ±0.49 st stays, 0.51 st moves.
    expect(Note(frequency: 440 * pow(2, 0.49 / 12)).midi == 69, "+0.49 st rounds to A4")
    expect(Note(frequency: 440 * pow(2, 0.51 / 12)).midi == 70, "+0.51 st rounds to A♯4")
    expect(Note(frequency: 440 * pow(2, -0.49 / 12)).midi == 69, "−0.49 st rounds to A4")
    near(Note.midiValue(frequency: 880), 81, 1e-9, "880 Hz midiValue")
}

// MARK: - Zones and presets

@MainActor func testZones() {
    group("PerceivedGender zone boundaries (145 / 175 Hz)")
    expect(PerceivedGender(frequency: 144.99) == .male, "144.99 Hz → male")
    expect(PerceivedGender(frequency: 145) == .ambiguous, "145 Hz → ambiguous")
    expect(PerceivedGender(frequency: 174.99) == .ambiguous, "174.99 Hz → ambiguous")
    expect(PerceivedGender(frequency: 175) == .female, "175 Hz → female")
    for zone in [PerceivedGender.male, .ambiguous, .female] {
        expect(PerceivedGender(frequency: zone.typicalFrequency) == zone, "\(zone) typical pitch inside its zone")
        near(zone.commonness(at: zone.typicalFrequency), 1, 1e-9, "\(zone) commonness peak")
        near(zone.resonanceCommonness(at: zone.typicalResonance), 1, 1e-9, "\(zone) resonance commonness peak")
    }

    group("GoalPreset ranges stay inside their zones")
    let titles = GoalPreset.allCases.map(\.title)
    expect(titles == titles.sorted(), "presets listed alphabetically: \(titles)")
    for p in GoalPreset.allCases {
        let r = p.range
        expect(r.low <= r.high, "\(p.title) range ordered")
        for m in r.low...r.high {
            expect(PerceivedGender(frequency: Note(midi: m).frequency) == p.zone,
                   "\(p.title): \(Note(midi: m).name) inside \(p.zone)")
        }
        expect(p.resonance.low >= 0 && p.resonance.high <= 100, "\(p.title) resonance within 0–100")
        expect(p.resonance.low <= p.zone.typicalResonance && p.zone.typicalResonance <= p.resonance.high,
               "\(p.title) resonance band contains the zone's typical score")
        expect(GoalPreset.matching(low: r.low, high: r.high, resonanceLow: p.resonance.low,
                                   resonanceHigh: p.resonance.high) == p, "\(p.title) matching round trip")
    }
    expect(GoalPreset.label(low: 0, high: 0, resonanceLow: 0, resonanceHigh: 0) == "Not set", "unset label")
    expect(GoalPreset.label(low: 50, high: 52, resonanceLow: 0, resonanceHigh: 0) == "Custom", "custom label")
}

// MARK: - Resonance scorer and bins

@MainActor func testResonance() {
    group("ResonanceScorer endpoints")
    near(ResonanceScorer.score(spacing: 900), 0, 1e-9, "ΔF 900 → 0")
    near(ResonanceScorer.score(spacing: 1300), 100, 1e-9, "ΔF 1300 → 100")
    near(ResonanceScorer.score(spacing: 1100), 50, 1e-9, "ΔF 1100 → 50")
    near(ResonanceScorer.score(spacing: 700), 0, 1e-9, "clamped below")
    near(ResonanceScorer.score(spacing: 1600), 100, 1e-9, "clamped above")
    // Uniform 17.5 cm tube: odd quarter-wave resonances 500/1500/2500/3500 → ΔF 1000.
    let tube = [500.0, 1500, 2500, 3500].map { FormantAnalyzer.Formant(frequency: $0, bandwidth: 80) }
    near(ResonanceScorer.spacing(of: tube), 1000, 1e-6, "uniform tube ΔF")
    near(ResonanceScorer.tractLength(spacing: 1000), 17.5, 1e-9, "tract length")
    expect(ResonanceScorer.spacing(of: Array(tube.prefix(2))) == nil, "needs 3+ formants")
    let wideF1 = [FormantAnalyzer.Formant(frequency: 500, bandwidth: 600)] + tube.dropFirst()
    expect(ResonanceScorer.assigned(wideF1).first != 500, "very wide F1 skipped")

    group("GridCellCount.bin edges")
    let cases: [(Double, Int)] = [(-5, 0), (0, 0), (4.999, 0), (5, 1), (50, 10), (99.999, 19), (100, 19), (150, 19)]
    for (score, bin) in cases {
        expect(GridCellCount.bin(forResonance: score) == bin, "score \(score) → bin \(bin), got \(GridCellCount.bin(forResonance: score))")
    }
}

// MARK: - Heat map

func session(_ start: Date, duration: Double = 300, medianHz: Double = 180, resonance: Double? = 60,
             cells: [(Int, Int, Double)] = []) -> PracticeSession {
    let s = PracticeSession(start: start, duration: duration, voicedSeconds: duration / 2, medianHz: medianHz,
                            p10Hz: medianHz * 0.9, p90Hz: medianHz * 1.1, medianResonance: resonance)
    for (m, b, sec) in cells { s.cells.append(GridCellCount(pitchMidi: m, resonanceBin: b, seconds: sec)) }
    return s
}

@MainActor func testHeatmap() {
    group("HeatmapBinner totals and periods")
    let a = session(daysAgo(0), cells: [(57, 10, 30), (58, 10, 20)])
    let b = session(daysAgo(1), cells: [(57, 10, 15), (60, 12, 5)])
    let cells = HeatmapBinner.cells(from: [a, b])
    near(cells.reduce(0) { $0 + $1.seconds }, 70, 1e-9, "total seconds preserved")
    near(cells.first { $0.midi == 57 && $0.bin == 10 }?.seconds, 45, 1e-9, "same cell merged across sessions")
    expect(cells.count == 3, "3 distinct cells, got \(cells.count)")

    let old = session(daysAgo(8))
    let ancient = session(daysAgo(40))
    let all = [a, b, old, ancient]
    expect(HeatmapBinner.sessions(all, in: .today, now: now).count == 1, "today: 1 session")
    expect(HeatmapBinner.sessions(all, in: .week, now: now).count == 2, "week: 2 sessions")
    expect(HeatmapBinner.sessions(all, in: .month, now: now).count == 3, "month: 3 sessions")
    expect(HeatmapBinner.sessions(all, in: .all, now: now).count == 4, "all: 4 sessions")
    let points = HeatmapBinner.points(from: [b, session(daysAgo(2), resonance: nil), a])
    expect(points.count == 2, "points skip sessions without resonance")
    expect(points.first?.date == b.start, "points sorted by date")
}

// MARK: - Goals

@MainActor func testGoals() {
    group("GoalRange closeness and direction")
    let g = GoalRange(low: 55, high: 59)!
    let hz = { (m: Double) in 440 * pow(2, (m - 69) / 12) }
    near(g.closeness(of: hz(57)), 1, 1e-9, "inside → 1")
    near(g.closeness(of: hz(55)), 1, 1e-9, "at low edge → 1")
    near(g.closeness(of: hz(52)), 0.5, 1e-9, "3 st below → 0.5")
    near(g.closeness(of: hz(62)), 0.5, 1e-9, "3 st above → 0.5")
    near(g.closeness(of: hz(49)), 0, 1e-9, "6 st below → 0")
    near(g.closeness(of: hz(40)), 0, 1e-9, "far below → 0")
    expect(g.direction(of: hz(54)) == .higher, "1 st below → higher")
    expect(g.direction(of: hz(54.6)) == nil, "within half a semitone → no nudge")
    expect(g.direction(of: hz(57)) == nil, "inside → nil")
    expect(g.direction(of: hz(60)) == .lower, "1 st above → lower")
    expect(GoalRange(low: 0, high: 5) == nil, "unset low → nil")
    expect(GoalRange(low: 60, high: 59) == nil, "inverted → nil")
    expect(g.contains(midi: 55) && g.contains(midi: 59) && !g.contains(midi: 60), "contains is inclusive")

    group("ResonanceGoal")
    expect(ResonanceGoal(low: 50, high: 53) == nil, "narrower than 4 → nil")
    let r = ResonanceGoal(low: 40, high: 60)!
    expect(r.direction(of: 30) == .brighter && r.direction(of: 70) == .darker && r.direction(of: 50) == nil, "direction")
    let clamped = ResonanceGoal(low: -10, high: 120)!
    expect(clamped.low == 0 && clamped.high == 100, "clamped to 0–100")
}

// MARK: - StrainGuard

func quality(hnr: Double = 20, cpp: Double = 20, jitter: Double = 0.5, shimmer: Double = 3, level: Double = -30) -> VoiceQuality {
    VoiceQuality(h1h2: 4, alphaRatio: -18, cpp: cpp, hnr: hnr, jitter: jitter, shimmer: shimmer, level: level)
}

/// Feeds `seconds` of 5 Hz ticks; returns the first alert and when it came.
@MainActor func feed(_ guardian: StrainGuard, seconds: Double, from start: Date, pitch: Double = 180,
                     quality q: VoiceQuality?, noisy: Bool = false) -> (StrainGuard.Alert?, Double) {
    var t = 0.0
    while t < seconds {
        guardian.observe(tick: 0.2, pitch: pitch, quality: q, noisy: noisy, now: start.addingTimeInterval(t))
        if let a = guardian.alert { return (a, t) }
        t += 0.2
    }
    return (nil, t)
}

@MainActor func testStrain() {
    let defaults = UserDefaults.standard
    defaults.set(true, forKey: StrainGuard.alertsKey)
    defaults.set(30, forKey: StrainGuard.capKey)
    let baseline = QualitySummary(Array(repeating: quality(), count: 50))
    let start = Date.now

    group("StrainGuard rules on scripted inputs")
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let (alert, _) = feed(g, seconds: 120, from: start, quality: quality())
        expect(alert == nil, "steady voice at baseline: no alert, got \(String(describing: alert))")
        expect(g.health == .steady, "steady voice → health steady, got \(g.health)")
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let (alert, t) = feed(g, seconds: 60, from: start, quality: quality(hnr: 12, cpp: 12, jitter: 2))
        if case .strain(let reasons)? = alert {
            expect(reasons.count >= 2, "noisier tone + unsteady pitch → 2+ reasons: \(reasons)")
            expect(t >= 9.6 && t <= 12, "alert after ~10 s of voice (50 ticks from t = 0), got \(t) s")
        } else {
            expect(false, "two measures off → strain alert, got \(String(describing: alert))")
        }
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let (alert, _) = feed(g, seconds: 60, from: start, quality: quality(hnr: 12))
        expect(alert == nil, "one measure off → no alert")
        expect(g.health == .watch, "one measure off → health watch, got \(g.health)")
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 200)
        let (alert, _) = feed(g, seconds: 90, from: start, pitch: 250, quality: quality())
        if case .strain(let reasons)? = alert {
            expect(reasons.contains { $0.contains("top of your range") }, "sustained high reason: \(reasons)")
        } else { expect(false, "a minute above the top of the range → alert") }
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let (alert, _) = feed(g, seconds: 60, from: start, quality: quality(level: -15))
        if case .strain(let reasons)? = alert {
            expect(reasons.contains { $0.contains("loudly") }, "sustained loud reason: \(reasons)")
        } else { expect(false, "15 dB over baseline for 30 s → alert") }
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        _ = feed(g, seconds: 30, from: start, quality: quality(), noisy: true)
        expect(g.health == .noisy, "noisy → health noisy, got \(g.health)")
    }
    do {
        defaults.set(false, forKey: StrainGuard.alertsKey)
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let (alert, _) = feed(g, seconds: 60, from: start, quality: quality(hnr: 12, cpp: 12, jitter: 2))
        expect(alert == nil, "strain alerts off → no strain alert")
        defaults.set(true, forKey: StrainGuard.alertsKey)
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let (first, t) = feed(g, seconds: 60, from: start, quality: quality(hnr: 12, cpp: 12, jitter: 2))
        expect(first != nil, "cooldown setup: first alert")
        g.rest()
        let (second, _) = feed(g, seconds: 200, from: start.addingTimeInterval(t + 1),
                               quality: quality(hnr: 12, cpp: 12, jitter: 2))
        expect(second == nil, "no second strain alert inside the 5-minute cooldown")
        let before = g.strainSignals
        _ = feed(g, seconds: 30, from: start.addingTimeInterval(t + 210), quality: quality(hnr: 12, cpp: 12, jitter: 2))
        expect(g.strainSignals > before, "strain inside the cooldown still counts as a strain signal (#37)")
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
        let before = g.strainSignals
        _ = feed(g, seconds: 120, from: start, quality: quality())
        expect(g.strainSignals == before, "steady voice → no strain signals")
    }

    group("StrainGuard sustained-high limit follows the goal (#37)")
    expect(StrainGuard.comfortableTop(baselineHz: nil, goal: GoalRange(low: 55, high: 60)) == nil, "no baseline → no limit")
    near(StrainGuard.comfortableTop(baselineHz: 110, goal: nil), 220, 1e-9, "no goal → an octave above the baseline")
    // Baseline 110 Hz, goal G3–D4 (55–62): goal top + 2 = E4 (64), 329.6 Hz, is above 220 Hz.
    near(StrainGuard.comfortableTop(baselineHz: 110, goal: GoalRange(low: 55, high: 62)), Note(midi: 64).frequency, 1e-9,
         "goal above the octave → limit 2 semitones over the goal top")
    // Baseline 200 Hz, goal A2–E3 (45–52): the octave (400 Hz) stays the limit.
    near(StrainGuard.comfortableTop(baselineHz: 200, goal: GoalRange(low: 45, high: 52)), 400, 1e-9,
         "goal below the octave → octave limit unchanged")
    do {
        let g = StrainGuard()
        let top = StrainGuard.comfortableTop(baselineHz: 110, goal: GoalRange(low: 55, high: 62))
        g.beginSession(priorToday: 0, baseline: baseline, topHz: top)
        let (alert, _) = feed(g, seconds: 90, from: start, pitch: 270, quality: quality())
        expect(alert == nil, "a minute and a half inside the goal (270 Hz) → no sustained-high alert, got \(String(describing: alert))")
    }

    group("StrainGuard daily cap")
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 30 * 60 - 1, baseline: baseline, topHz: 300)
        let (alert, t) = feed(g, seconds: 5, from: start, quality: quality())
        expect(alert == .dailyCap(minutes: 30), "cap reached → dailyCap alert, got \(String(describing: alert))")
        expect(t <= 1.2, "cap alert within a second of 30:00, got \(t) s")
        g.dismiss()  // "5 more minutes"
        let (again, _) = feed(g, seconds: 60, from: start.addingTimeInterval(2), quality: quality())
        expect(again == nil, "5 more minutes: no cap alert for the next minute")
    }
    do {
        let g = StrainGuard()
        g.beginSession(priorToday: 30 * 60 - 1, baseline: baseline, topHz: 300)
        let (alert, _) = feed(g, seconds: 5, from: start, quality: quality())
        expect(alert == .dailyCap(minutes: 30), "cap overrun setup: cap alert")
        // Practice runs on for 8 minutes with the alert still showing.
        var t = 2.0
        while t < 8 * 60 { g.observe(tick: 0.2, pitch: 180, quality: quality(), now: start.addingTimeInterval(t)); t += 0.2 }
        g.dismiss()
        let (again, _) = feed(g, seconds: 4 * 60, from: start.addingTimeInterval(t), quality: quality())
        expect(again == nil, "5 more minutes after an 8-minute overrun: no cap alert for 4 minutes (#37)")
        let (later, _) = feed(g, seconds: 2 * 60, from: start.addingTimeInterval(t + 4 * 60), quality: quality())
        expect(later == .dailyCap(minutes: 30), "cap alert returns after the extra 5 minutes")
    }
}

// MARK: - ExerciseLog

@MainActor func testExerciseLog() {
    group("ExerciseLog day rollover")
    let day1 = daysAgo(1, hour: 23)
    let day2 = daysAgo(0, hour: 0)
    var stored = ExerciseLog.marking("warmup", in: "", on: day1)
    stored = ExerciseLog.marking("hold", in: stored, on: day1)
    expect(ExerciseLog.done(in: stored, on: day1) == ["warmup", "hold"], "both marked on day 1")
    expect(ExerciseLog.done(in: stored, on: day2).isEmpty, "empty after midnight")
    stored = ExerciseLog.marking("slides", in: stored, on: day2)
    expect(ExerciseLog.done(in: stored, on: day2) == ["slides"], "day 2 starts fresh")
    expect(ExerciseLog.done(in: "garbage", on: day2).isEmpty, "malformed string → empty")
}

// MARK: - Progression (S14)

func result(_ id: String, _ date: Date, passed: Bool = true, target: Int? = nil, hz: Double? = nil) -> ExerciseResult {
    let r = ExerciseResult(date: date, exerciseID: id, stage: 1, passed: passed, voicedSeconds: 30, strainAlerts: passed ? 0 : 1)
    r.targetMidi = target
    r.medianHz = hz
    return r
}

func input(_ stage: Stage, sessions: [PracticeSession] = [], results: [ExerciseResult] = [], strain: [Date] = [],
           baselineHz: Double? = 110, goal: GoalRange? = GoalRange(low: 57, high: 61),
           resonance: ResonanceGoal? = nil, holdStep: Int = 0) -> Progression.Input {
    Progression.Input(now: now, stage: stage, stageStart: nil, sessions: sessions, results: results,
                      strainDates: strain, baselineHz: baselineHz, goal: goal, resonanceGoal: resonance,
                      holdStep: holdStep, capMinutes: 30)
}

@MainActor func testProgression() {
    group("Today's plan")
    for stage in Stage.allCases {
        for remaining in 0...40 {
            let plan = Progression.plan(stage: stage, remainingMinutes: remaining, on: now)
            expect(plan.minutes <= remaining, "stage \(stage.rawValue), \(remaining) min left: plan is \(plan.minutes) min")
            if !plan.items.isEmpty {
                expect(plan.items.first?.role == .warmUp && plan.items.last?.role == .coolDown,
                       "stage \(stage.rawValue): starts with warm-up, ends with cool-down")
                let core = plan.items.filter { $0.role == .stage }
                expect(!core.isEmpty && core.count <= 3, "stage \(stage.rawValue): 1–3 stage exercises")
                expect(core.allSatisfy { $0.exercise.stages.contains(stage.rawValue) }, "stage exercises belong to the stage")
                for r in plan.items where r.role == .review {
                    expect(!r.exercise.stages.contains(stage.rawValue) && (r.exercise.stages.min() ?? 9) < stage.rawValue,
                           "review comes from an earlier stage")
                }
            }
        }
        let full = Progression.plan(stage: stage, remainingMinutes: 30, on: now)
        expect(!full.trimmed, "stage \(stage.rawValue): full plan fits in 30 min")
    }
    expect(Progression.plan(stage: .foundations, remainingMinutes: 30, on: now).items.allSatisfy { $0.role != .review },
           "stage 1 has no review")
    expect(Progression.plan(stage: .resonance, remainingMinutes: 30, on: now).items.contains { $0.role == .review },
           "stage 3 has a review")
    expect(Progression.plan(stage: .foundations, remainingMinutes: 2, on: now).items.isEmpty, "no room → empty plan")

    group("Stage 2 hold steps")
    // Baseline 110 Hz = A2 (45); goal 57–61 → final 59.
    expect(Progression.firstHoldStep(goal: GoalRange(low: 57, high: 61), baselineHz: 110) == 45, "starts at baseline")
    expect(Progression.finalHoldStep(goal: GoalRange(low: 57, high: 61), baselineHz: 110) == 59, "ends at goal midpoint")
    let oneDay = [result("hold", daysAgo(1), target: 45), result("hold", daysAgo(1, hour: 19), target: 45)]
    expect(Progression.nextHoldStep(input(.pitch, results: oneDay)) == 45, "2 passes on the same day: stays")
    let twoDays = [result("hold", daysAgo(2), target: 45), result("hold", daysAgo(1), target: 45)]
    expect(Progression.nextHoldStep(input(.pitch, results: twoDays)) == 46, "2 separate days: up 1 semitone")
    let failed = [result("hold", daysAgo(2), target: 45), result("hold", daysAgo(1), passed: false, target: 45)]
    expect(Progression.nextHoldStep(input(.pitch, results: failed)) == 45, "a strain-failed hold doesn't count")
    let wrongStep = [result("hold", daysAgo(2), target: 50), result("hold", daysAgo(1), target: 50)]
    expect(Progression.nextHoldStep(input(.pitch, results: wrongStep)) == 45, "passes at another note don't count")
    let down = input(.pitch, results: [result("hold", daysAgo(2), target: 60), result("hold", daysAgo(1), target: 60)],
                     baselineHz: Note(midi: 60).frequency, goal: GoalRange(low: 45, high: 49))
    expect(Progression.nextHoldStep(down) == 59, "goal below baseline: steps down")
    let atGoal = [result("hold", daysAgo(2), target: 59), result("hold", daysAgo(1), target: 59)]
    expect(Progression.nextHoldStep(input(.pitch, results: atGoal, holdStep: 59)) == 59, "stops at the goal")
    expect(Progression.currentHoldStep(stored: 80, goal: GoalRange(low: 57, high: 61), baselineHz: 110) == 59,
           "stored step past the goal is clamped")
    let ready = (1...7).map { result("hold", daysAgo($0), target: 59) }
    let readyStatus = Progression.status(input(.pitch, sessions: (1...7).map { session(daysAgo($0)) },
                                               results: ready, holdStep: 59))
    expect(readyStatus.ready, "stage 2 ready at the goal with 3+ passing days: \(readyStatus.criteria.filter { !$0.met }.map(\.text))")

    group("Safety holds the stage")
    let practised = (1...6).map { session(daysAgo($0)) }
    let warmups = (1...6).map { result("warmup", daysAgo($0)) }
    let clean = Progression.status(input(.foundations, sessions: practised, results: warmups))
    expect(clean.ready, "stage 1 ready with 6 days, warm-ups and a baseline: \(clean.criteria.filter { !$0.met }.map(\.text))")
    expect(!Progression.status(input(.foundations, sessions: practised, results: warmups, baselineHz: nil)).ready,
           "no baseline → not ready")
    expect(!Progression.status(input(.foundations, sessions: practised, results: warmups, strain: [daysAgo(1)])).ready,
           "strain alert yesterday → held")
    expect(Progression.status(input(.foundations, sessions: practised, results: warmups, strain: [daysAgo(4)])).ready,
           "strain alert 4 days ago → no longer holds")
    let capped = practised + [session(daysAgo(0), duration: 30 * 60)]
    expect(!Progression.status(input(.foundations, sessions: capped, results: warmups)).ready, "a day at the cap → held")
    let fewWarmups = Array(warmups.prefix(2))
    expect(!Progression.status(input(.foundations, sessions: practised, results: fewWarmups)).ready,
           "warm-up on 2 of 6 days → not ready")
    expect(!Progression.status(input(.fineTuning, sessions: practised)).ready, "last stage is never 'ready'")

    group("Silent exercises don't count (S16)")
    let silentWarmups = (1...6).map { result("warmup", daysAgo($0), passed: false) }
    let silent = Progression.status(input(.foundations, results: silentWarmups))
    expect(!silent.ready, "tapping through warm-ups without voice → not ready")
    expect(Progression.practiceDays(input(.foundations, results: silentWarmups), since: nil).isEmpty,
           "unpassed results aren't practice days")

    group("History stage markers")
    let path = [result("warmup", daysAgo(9)), result("warmup", daysAgo(5)), result("hold", daysAgo(4)),
                result("vowels", daysAgo(1))]
    path[1].stage = 2; path[2].stage = 2; path[3].stage = 3
    let changes = Progression.stageChanges(path)
    expect(changes.map(\.stage) == [.pitch, .resonance], "changes 1→2→3, got \(changes.map(\.stage.rawValue))")
    expect(changes.first?.date == daysAgo(5), "stage 2 marker at its first result")
    expect(Progression.stageChanges([result("warmup", daysAgo(1))]).isEmpty, "staying in stage 1 → no markers")

    group("Goal zone share (stage 4)")
    let goal = GoalRange(low: 57, high: 61)!
    let band = ResonanceGoal(low: 60, high: 80)!
    let mixed = session(daysAgo(1), cells: [(58, 14, 200), (50, 14, 100), (58, 5, 100)])
    near(Progression.zoneShareRecent(input(.combining, sessions: [mixed], goal: goal, resonance: band)), 0.5, 1e-9,
         "200 of 400 s in pitch and resonance goal")
    near(Progression.zoneShareRecent(input(.combining, sessions: [mixed], goal: goal, resonance: nil)), 0.75, 1e-9,
         "pitch goal only: 300 of 400 s")
    let thin = session(daysAgo(1), cells: [(58, 14, 100)])
    expect(Progression.zoneShareRecent(input(.combining, sessions: [thin], goal: goal)) == nil, "under 5 min → no reading")
    let beforeBreak = session(daysAgo(40), cells: [(58, 14, 400)])
    near(Progression.zoneShareRecent(input(.combining, sessions: [beforeBreak], goal: goal)), 1, 1e-9,
         "a break doesn't empty the measure: last practice days count, however long ago")
    let recentWeek = (1...7).map { session(daysAgo($0), cells: [(50, 14, 60)]) }
    near(Progression.zoneShareRecent(input(.combining, sessions: [beforeBreak] + recentWeek, goal: goal)), 0, 1e-9,
         "only the last 7 practice days count")

    group("Resonance days (stage 3)")
    let inBand = (1...3).map { session(daysAgo($0), cells: [(58, 14, 130)]) }  // bin 14 → 72.5, inside 60–80
    let resStatus = Progression.status(input(.resonance, sessions: inBand + (4...8).map { session(daysAgo($0)) },
                                             resonance: band))
    expect(resStatus.criteria.contains { $0.text.contains("resonance goal") && $0.met }, "3 days with 2+ min in band → met")
    let short = (1...3).map { session(daysAgo($0), cells: [(58, 14, 100)]) }
    let shortStatus = Progression.status(input(.resonance, sessions: short, resonance: band))
    expect(shortStatus.criteria.contains { $0.text.contains("resonance goal") && !$0.met }, "under 2 min a day → not met")

    group("Narrow resonance goal (#37)")
    // 63–67 is a legal 4-point band with no bin centre in it (62.5 and 67.5 are both outside).
    let narrow = ResonanceGoal(low: 63, high: 67)!
    let narrowDays = (1...3).map { session(daysAgo($0), cells: [(58, 13, 200)]) }  // bin 13 = 65–70, 2/5 inside
    let narrowStatus = Progression.status(input(.resonance, sessions: narrowDays + (4...8).map { session(daysAgo($0)) },
                                                resonance: narrow))
    expect(narrowStatus.criteria.contains { $0.text.contains("resonance goal") && !$0.met }, "200 s × 2/5 = 80 s a day → not met")
    let narrowLong = (1...3).map { session(daysAgo($0), cells: [(58, 12, 200), (58, 13, 200)]) }  // 60–65: 2/5, 65–70: 2/5
    let narrowLongStatus = Progression.status(input(.resonance, sessions: narrowLong + (4...8).map { session(daysAgo($0)) },
                                                    resonance: narrow))
    expect(narrowLongStatus.criteria.contains { $0.text.contains("resonance goal") && $0.met },
           "a band with no bin centre still collects time: 160 s a day → met")
    near(Progression.zoneShareRecent(input(.combining, sessions: [session(daysAgo(1), cells: [(58, 13, 400)])],
                                             goal: nil, resonance: narrow)), 0.4, 1e-9, "zone share counts the 2/5 of the bin inside")
}

// MARK: - Exercise library (S14 evidence review)

@MainActor func testExercises() {
    group("Exercise library")
    let ids = Exercise.all.map(\.id)
    expect(Set(ids).count == ids.count, "exercise ids are unique")
    for e in Exercise.all {
        expect(!e.basis.summary.isEmpty && !e.basis.citations.isEmpty, "\(e.id) has a basis with citations")
        if e.isSickDay {
            expect(e.stages.isEmpty, "sick-day exercise belongs to no stage")
        } else {
            expect(!e.stages.isEmpty && e.stages.isSubset(of: Set(1...6)), "\(e.id) stages within 1–6")
        }
        if case .guided(let steps) = e.kind {
            for s in steps {
                let lower = s.text.lowercased()
                for word in ["feminine", "masculine", "female", "male", "woman", "girl", "boy"] {
                    expect(!lower.contains(word), "\(e.id): step text is goal-neutral (found \"\(word)\")")
                }
            }
        }
    }
    expect(!Exercise.all.contains { $0.title.lowercased().contains("dog") }, "big dog / small dog reframed")
    expect(Exercise.with(id: Exercise.warmUpID)?.stages == Set(1...6), "warm-up every stage")
    expect(Exercise.with(id: Exercise.coolDownID)?.stages == Set(1...6), "cool-down every stage")
    for stage in 1...6 {
        let n = Exercise.all.filter { !$0.isWarmUp && !$0.isCoolDown && $0.stages.contains(stage) }.count
        expect(n >= 2, "stage \(stage) has 2+ exercises, got \(n)")
    }
}

// MARK: - Sick days (S20)

@MainActor func testSickDay() {
    group("Sick day mode")
    let q = { (hnr: Double, cpp: Double, jitter: Double, shimmer: Double) in
        QualitySummary([quality(hnr: hnr, cpp: cpp, jitter: jitter, shimmer: shimmer)])!
    }
    let base = q(20, 20, 0.5, 3)

    // Cap and day count
    expect(SickDay.cap(normal: 30, since: 0) == 30, "cap unchanged when off")
    expect(SickDay.cap(normal: 30, since: 1) == SickDay.capMinutes, "sick cap when on")
    expect(SickDay.cap(normal: 5, since: 1) == 5, "a lower own cap is kept")
    expect(SickDay.day(since: daysAgo(0, hour: 9), now: now) == 1, "day 1 on the first day")
    expect(SickDay.day(since: daysAgo(3, hour: 23), now: now) == 4, "day 4 three days later")

    // Plan: gentle exercise only, never in a stage plan
    let plan = SickDay.plan(remainingMinutes: 10)
    expect(plan.items.map(\.exercise.id) == [Exercise.sickDayID], "sick plan is the gentle exercise")
    expect(SickDay.plan(remainingMinutes: 1).items.isEmpty, "sick plan empty when the cap is used up")
    for stage in Stage.allCases {
        let ids = Progression.plan(stage: stage, remainingMinutes: 120, on: now).items.map(\.exercise.id)
        expect(!ids.contains(Exercise.sickDayID), "stage \(stage.rawValue) plan leaves out the sick-day exercise")
    }
    if let e = Exercise.with(id: Exercise.sickDayID), case .guided = e.kind {
        expect(true, "sick-day exercise is guided (no pitch target)")
    } else {
        expect(false, "sick-day exercise is guided (no pitch target)")
    }

    // Prompt: quality only, needs a baseline, quiet voice, two measures off, once a day
    let rough = q(14, 14, 1.4, 6)
    let ok = { (s: QualitySummary?, b: QualitySummary?, voiced: Double, noisy: Double?, since: Double, last: Double) in
        SickDay.suggests(session: s, voicedSeconds: voiced, noisyShare: noisy, baseline: b,
                         sickSince: since, lastPromptDay: last, now: now, calendar: calendar)
    }
    expect(ok(rough, base, 60, 0, 0, 0), "rough session prompts")
    expect(!ok(base, base, 60, 0, 0, 0), "usual voice doesn't prompt")
    expect(!ok(q(14, 14, 0.5, 3), base, 60, 0, 0, 0), "one measure off doesn't prompt")
    expect(!ok(rough, nil, 60, 0, 0, 0), "no baseline, no prompt")
    expect(!ok(rough, base, 20, 0, 0, 0), "too little voice, no prompt")
    expect(!ok(rough, base, 60, 0.5, 0, 0), "noisy session, no prompt")
    expect(!ok(rough, base, 60, 0, 1, 0), "already in sick day mode, no prompt")
    let today = calendar.startOfDay(for: now).timeIntervalSince1970
    expect(!ok(rough, base, 60, 0, 0, today), "only once a day")
    expect(ok(rough, base, 60, 0, 0, today - 86_400), "prompts again the next day")

    // Progression leaves sick days out
    var sickHold: [ExerciseResult] = []
    for d in [1, 2, 3] {
        let r = result("hold", daysAgo(d), target: 50)
        r.sick = true
        sickHold.append(r)
    }
    expect(Progression.nextHoldStep(input(.pitch, results: sickHold, holdStep: 50)) == 50,
           "sick-day hold passes don't move the step")
    let unsick = sickHold.map { r -> ExerciseResult in
        let c = result("hold", r.date, target: 50); return c
    }
    expect(Progression.nextHoldStep(input(.pitch, results: unsick, holdStep: 50)) == 51,
           "the same passes on healthy days do")
    let sickSessions = (0..<5).map { d -> PracticeSession in
        let s = session(daysAgo(d)); s.sick = true; return s
    }
    let c = Progression.criteria(input(.foundations, sessions: sickSessions))
    expect(c.first?.met == false && c.first?.text.contains("0 of 5") == true,
           "sick-day sessions aren't practice days: \(c.first?.text ?? "")")
    let healthy = HeatmapBinner.sessions(sickSessions + [session(daysAgo(0))], in: .week, now: now)
    expect(healthy.count == 1, "heat map and charts leave sick sessions out")
    expect(HeatmapBinner.sessions(sickSessions, in: .week, now: now, includeSick: true).count == 5,
           "session list can include them")

    // Usual range and back-to-baseline check
    let before = daysAgo(0)
    let usualSessions = [3, 5, 8].map { d -> PracticeSession in session(daysAgo(d), medianHz: 200) }
    let usual = SickDay.usualRange(usualSessions + sickSessions, before: before, calendar: calendar)
    near(usual?.low, 180, 1e-9, "usual range low (median p10)")
    near(usual?.high, 220, 1e-9, "usual range high (median p90)")
    expect(SickDay.usualRange(Array(usualSessions.prefix(2)), before: before, calendar: calendar) == nil,
           "needs 3 sessions for a usual range")
    expect(SickDay.usualRange([session(daysAgo(40))] + usualSessions.prefix(2), before: before, calendar: calendar) == nil,
           "only the 30 days before")

    let usualRange = (low: Note(midi: 54).frequency, high: Note(midi: 62).frequency)
    let slide = { (lo: Int, hi: Int) -> [Double] in
        (0..<200).map { Note(midi: lo).frequency * pow(2, Double(hi - lo) * Double($0) / 199 / 12) }
    }
    let back = SickDay.recovery(pitchHz: slide(52, 66), tick: 0.1, quality: base, baseline: base, usual: usualRange)
    expect(back?.rangeBack == true && back?.qualityBack == true && back?.looksBack == true, "full range and clarity back")
    let lowTop = SickDay.recovery(pitchHz: slide(52, 57), tick: 0.1, quality: base, baseline: base, usual: usualRange)
    expect(lowTop?.missingBelow == 0 && (lowTop?.missingAbove ?? 0) >= 3 && lowTop?.looksBack == false,
           "top of the range missing: \(String(describing: lowTop))")
    let highBottom = SickDay.recovery(pitchHz: slide(59, 66), tick: 0.1, quality: base, baseline: base, usual: usualRange)
    expect((highBottom?.missingBelow ?? 0) >= 3 && highBottom?.missingAbove == 0, "bottom of the range missing, treated alike")
    let hoarse = SickDay.recovery(pitchHz: slide(52, 66), tick: 0.1, quality: rough, baseline: base, usual: usualRange)
    expect(hoarse?.qualityBack == false && hoarse?.looksBack == false, "clarity still off")
    let noUsual = SickDay.recovery(pitchHz: slide(52, 66), tick: 0.1, quality: nil, baseline: nil, usual: nil)
    expect(noUsual?.rangeBack == nil && noUsual?.qualityBack == nil && noUsual?.looksBack == true, "nothing to compare")
    expect(SickDay.recovery(pitchHz: slide(52, 66).prefix(50).map { $0 }, tick: 0.1, quality: nil, baseline: nil, usual: nil) == nil,
           "too little voice, no result")
    if let lowTop { expect(SickDay.summary(lowTop).contains { $0.contains("at the top") }, "summary names the missing end") }

    // Wording stays goal-neutral
    let words = (steps(of: Exercise.with(id: Exercise.sickDayID)!) + SickDay.checkSteps.map(\.text)).joined(separator: " ").lowercased()
    for word in ["feminine", "masculine", "female", "male", "woman", "girl", "boy", "higher voice", "lower voice"] {
        expect(!words.contains(word), "sick-day wording is goal-neutral (found \"\(word)\")")
    }
}

// MARK: - Long breaks

@MainActor func testLongBreak() {
    group("Long breaks: when ease-in applies")
    let before = (25...30).map { daysAgo($0) }
    expect(LongBreak.easingIn(practice: before, strainDates: [], now: now), "first day back after 25 days eases in")
    expect(!LongBreak.easingIn(practice: (2...10).map { daysAgo($0) }, strainDates: [], now: now), "no break → normal")
    expect(!LongBreak.easingIn(practice: [], strainDates: [], now: now), "first ever practice → normal (no break)")
    expect(LongBreak.easingIn(practice: [daysAgo(21)], strainDates: [], now: now), "exactly 21 days counts as a break")
    expect(!LongBreak.easingIn(practice: [daysAgo(20)], strainDates: [], now: now), "20 days doesn't")
    expect(LongBreak.easingIn(practice: before + [daysAgo(0, hour: 9)], strainDates: [], now: now),
           "practising on day 1 doesn't change day 1")
    expect(!LongBreak.easingIn(practice: before + [daysAgo(1)], strainDates: [], now: now),
           "day 2 after a good day 1 → back to normal early")
    expect(LongBreak.easingIn(practice: before + [daysAgo(1)], strainDates: [daysAgo(1)], now: now),
           "day 2 after strain on day 1 still eases in")
    expect(!LongBreak.easingIn(practice: before + [daysAgo(2), daysAgo(1)], strainDates: [daysAgo(2), daysAgo(1)], now: now),
           "day 3 is always normal")
    expect(!LongBreak.easingIn(practice: before + [daysAgo(1)], strainDates: [daysAgo(26)], now: now),
           "strain before the break doesn't count")

    group("Long breaks: what eases")
    let warm = Exercise.with(id: Exercise.warmUpID)!, hold = Exercise.with(id: Exercise.holdID)!
    expect(LongBreak.eased(warm).minutes > warm.minutes, "warm-up is longer (\(warm.minutes) → \(LongBreak.eased(warm).minutes) min)")
    if case .hold(let s, let reps) = LongBreak.eased(hold).kind {
        expect(s == 7 && reps == 3, "holds 10 s → 7 s, same reps; got \(s) s × \(reps)")
    } else { expect(false, "hold stays a hold") }
    expect(LongBreak.eased(hold).summary.contains("7 seconds"), "hold summary says 7 seconds")
    let slides = Exercise.with(id: "slides")!
    expect(LongBreak.eased(slides) == slides, "other exercises unchanged")
    let base = Note(midi: 48).frequency
    expect(LongBreak.easedTarget(57, baselineHz: base) == 54, "9 st above baseline → pulled back 3")
    expect(LongBreak.easedTarget(39, baselineHz: base) == 42, "9 st below baseline → pulled back 3 (same both ways)")
    expect(LongBreak.easedTarget(57, baselineHz: nil) == 57, "no baseline → unchanged")
    expect(LongBreak.easedTarget(49, baselineHz: base) == 49, "1 st away rounds to no change")

    group("Long breaks: charts show a gap")
    let dates = [daysAgo(60), daysAgo(55), daysAgo(20), daysAgo(19), daysAgo(1)]
    expect(LongBreak.segments(dates) == [0, 0, 1, 1, 1], "a new line after 35 days away, got \(LongBreak.segments(dates))")
    expect(LongBreak.segments([]) == [], "no dates")

    group("Long breaks: stricter strain limits while easing in")
    let baseline = QualitySummary(Array(repeating: quality(), count: 50))
    // HNR and CPP 3.5 dB down, jitter +0.45 (limits +0.5 normal, +0.4 eased): under the normal limits, over the eased ones.
    let slightly = quality(hnr: 16.5, cpp: 16.5, jitter: 0.95)
    let normal = StrainGuard(), easing = StrainGuard()
    normal.beginSession(priorToday: 0, baseline: baseline, topHz: 300)
    easing.beginSession(priorToday: 0, baseline: baseline, topHz: 300, limits: .easingIn)
    expect(feed(normal, seconds: 60, from: .now, quality: slightly).0 == nil, "normal limits: no alert")
    expect(feed(easing, seconds: 60, from: .now, quality: slightly).0 != nil, "eased limits: alert")

    group("Long breaks: progression keeps what was done")
    let stageDays = (40...52).map { session(daysAgo($0)) }
    let fine = Progression.status(input(.fineTuning, sessions: stageDays))
    expect(fine.criteria.first?.met == true, "12+ stage days before a break still count: \(fine.criteria.first?.text ?? "")")
}

// MARK: - Regional spelling

func steps(of e: Exercise) -> [String] {
    if case .guided(let steps) = e.kind { return steps.map(\.text) }
    return []
}

@MainActor func testRegionalSpelling() {
    group("RegionalSpelling (US / Canada / UK, AU, NZ)")
    typealias R = RegionalSpelling
    expect(R.variant(preferredLanguages: ["en-US"], region: "GB") == .american, "en-US → American")
    expect(R.variant(preferredLanguages: ["en-CA"], region: "US") == .canadian, "en-CA → Canadian")
    expect(R.variant(preferredLanguages: ["en-GB"], region: "US") == .british, "en-GB → British")
    expect(R.variant(preferredLanguages: ["en-AU"], region: "US") == .australian, "en-AU → Australian")
    expect(R.variant(preferredLanguages: ["en-NZ"], region: "US") == .newZealand, "en-NZ → New Zealand")
    expect(R.variant(preferredLanguages: ["en"], region: "CA") == .canadian, "en + region CA → Canadian")
    expect(R.variant(preferredLanguages: ["en"], region: "NZ") == .newZealand, "en + region NZ → New Zealand")
    expect(R.variant(preferredLanguages: [], region: nil) == .british, "unknown → British")

    let slp = "Not a substitute for a speech-language pathologist."
    expect(R.apply(slp, variant: .american) == slp, "US keeps speech-language pathologist")
    expect(R.apply(slp, variant: .canadian) == slp, "Canada keeps speech-language pathologist")
    expect(R.apply(slp, variant: .british) == "Not a substitute for a speech and language therapist.", "UK term")
    expect(R.apply(slp, variant: .australian) == "Not a substitute for a speech pathologist.", "AU term")
    expect(R.apply(slp, variant: .newZealand) == "Not a substitute for a speech-language therapist.", "NZ term")
    for region in ["US", "CA", "GB", "AU", "NZ", nil] {
        expect(R.directory(region: region).url.scheme == "https", "directory link for \(region ?? "unknown")")
    }
    expect(R.directory(region: "AU").url.host?.contains("speechpathologyaustralia") == true, "AU directory")
    expect(R.directory(region: "IS").url.host == "www.talmein.is", "Iceland directory")
    expect(R.variant(preferredLanguages: ["en-IS"], region: "IS") == .british, "en-IS → British spelling")
    expect(R.variant(preferredLanguages: ["is-IS"], region: "IS") == .british, "Icelandic device → British spelling")

    let src = "Practise the colour drill; you've practised. Recognised by my mum. Grey, centre, Control Centre."
    for v in [R.Variant.british, .australian, .newZealand] { expect(R.apply(src, variant: v) == src, "\(v) spelling unchanged") }
    expect(R.apply(src, variant: .american) == "Practice the color drill; you've practiced. Recognized by my mom. Gray, center, Control Center.",
           "American: \(R.apply(src, variant: .american))")
    expect(R.apply(src, variant: .canadian) == "Practise the color drill; you've practised. Recognized by my mom. Grey, centre, Control Centre."
           .replacingOccurrences(of: "color", with: "colour"),
           "Canadian: \(R.apply(src, variant: .canadian))")
    expect(R.apply("Daily practice cap, maximum, summer, Colour-blind", variant: .american) == "Daily practice cap, maximum, summer, Color-blind",
           "whole words only")

    // Every exercise and stage string comes out free of British forms for US users.
    let british = try! NSRegularExpression(pattern: "\\b([Pp]ractis|[Cc]olour|[Aa]nalys(e|ed|es|ing)\\b|[Oo]rganis|[Pp]ersonalis|[Rr]ealis|[Ss]ummaris|[Mm]inimis|[Aa]pologis|[Cc]entre|[Rr]ecognis|[Gg]rey\\b|[Mm]um\\b|speech-language patholog)")
    var texts = Exercise.all.flatMap { [$0.title, $0.summary, $0.basis.summary, $0.basis.strength.label] + steps(of: $0) }
    texts.append(RainbowPassage.text)
    for t in texts {
        let us = R.apply(t, variant: .american)
        expect(british.firstMatch(in: us, range: NSRange(us.startIndex..., in: us)) == nil, "British form left for US: \(us.prefix(60))")
    }

    // UI literals with a British form must go through Text(regional:).
    let ui = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../VoiceMapper/UI")
    let files = (try? FileManager.default.contentsOfDirectory(at: ui, includingPropertiesForKeys: nil)) ?? []
    expect(files.count > 5, "found UI sources")
    for file in files where file.pathExtension == "swift" {
        let lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").components(separatedBy: "\n")
        for (i, line) in lines.enumerated() where line.contains("\"") && !line.contains("regional") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("@AppStorage") { continue }
            let literals = line.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element).joined(separator: " ")
            expect(british.firstMatch(in: literals, range: NSRange(literals.startIndex..., in: literals)) == nil,
                   "\(file.lastPathComponent):\(i + 1) shows British spelling without Text(regional:)")
        }
    }
}

// MARK: - Access (free trial and one-time unlock)

@MainActor func testAccess() {
    group("Access (14-day trial, one-time unlock)")
    typealias A = Access
    let start = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 21, minute: 30))!
    let end = A.trialEnd(start: start, calendar: calendar)
    expect(end == calendar.date(from: DateComponents(year: 2026, month: 6, day: 16))!,
           "trial started Jun 1 at 21:30 ends at the start of Jun 16: \(end)")
    expect(end.timeIntervalSince(start) >= Double(A.trialDays) * 86_400, "trial lasts at least 14 full days")
    expect(A.state(unlocked: false, trialStart: nil, now: start) == .notStarted, "no trial, no unlock: not started")
    expect(A.state(unlocked: false, trialStart: start, now: start) == .trial(ends: end), "trial open on day 1")
    let lastMinute = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 59))!
    expect(A.state(unlocked: false, trialStart: start, now: lastMinute).isOpen, "trial still open late on Jun 15")
    expect(A.state(unlocked: false, trialStart: start, now: end) == .trialEnded, "trial over at the end time")
    expect(!A.State.trialEnded.isOpen && !A.State.notStarted.isOpen, "ended and not-started are closed")
    expect(A.state(unlocked: true, trialStart: start, now: end) == .unlocked, "unlock wins after the trial")
    expect(A.state(unlocked: true, trialStart: nil, now: start) == .unlocked, "unlock without a trial")
    // A clock set back before the trial started still counts as the trial (open), never as an error.
    expect(A.state(unlocked: false, trialStart: start, now: daysAgo(30)).isOpen, "clock earlier than start stays open")
    expect(A.trialProductID != A.unlockProductID, "two distinct product IDs")
    // The store answering without the trial (products not approved) must never lock anyone out.
    expect(A.state(unlocked: false, trialStart: nil, trialOffered: false, now: start) == .trialUnavailable,
           "store without the trial product: trial unavailable")
    expect(A.State.trialUnavailable.isOpen, "trial unavailable stays open")
    expect(A.state(unlocked: false, trialStart: start, trialOffered: false, now: end) == .trialEnded,
           "a started trial still ends even if the product later disappears")
    expect(A.state(unlocked: true, trialStart: nil, trialOffered: false, now: start) == .unlocked, "unlock wins")
    // Wording rules: say the length, the price and that nothing renews; no urgency.
    let offer = A.trialOffer(price: "$4.99")
    expect(offer.contains("14 days") && offer.contains("$4.99") && offer.contains("Nothing renews"),
           "trial offer names length, price, no renewal")
    for text in [offer, A.trialEndedNote(price: "$4.99"), A.statusText(.trial(ends: end), calendar: calendar)] {
        for banned in ["hurry", "only ", "left!", "don't miss", "last chance", "expires soon", "days left"] {
            expect(!text.lowercased().contains(banned), "no pressure wording (\(banned)) in: \(text)")
        }
    }
    expect(A.statusText(.trial(ends: end), calendar: calendar).contains("15"), "status names the last trial day (Jun 15)")
}

// MARK: - Drive practice

@MainActor func testDrivePractice() {
    typealias D = DrivePractice
    let all = Set(Exercise.all.map(\.id))
    func input(_ stage: Stage = .foundations, done: Set<String>? = nil, today: Set<String> = [], baseline: Double? = 130,
               hold: Int? = 50, minutes: Int = 30) -> D.Input {
        D.Input(stage: stage, donePhone: done ?? all, doneToday: today, baselineHz: baseline,
                passedHoldMidi: hold, remainingMinutes: minutes, now: now)
    }
    func ids(_ s: D.Session) -> [String] { s.segments.compactMap(\.exerciseID) }

    group("Drive practice: when it's offered")
    expect(D.availability(input()) == .ready([.short, .full]), "both lengths with plenty of time left")
    expect(D.availability(input(minutes: 9)) == .ready([.short]), "9 min left: short only")
    expect(D.availability(input(minutes: 4)) == .capReached, "4 min left: not offered")
    expect(D.availability(input(done: [Exercise.warmUpID])) == .needsPhoneFirst, "cool-down not done on the phone yet")
    var i = input(); i.sick = true
    expect(D.availability(i) == .sickDay, "off in sick day mode")
    i = input(); i.resting = true
    expect(D.availability(i) == .resting, "off during a strain rest")
    i = input(); i.isOpen = false
    expect(D.availability(i) == .locked, "follows the trial and unlock")
    i = input(); i.easingIn = true
    expect(D.availability(i) == .ready([.short]), "short only while easing back in")

    group("Drive practice: sessions")
    for stage in Stage.allCases {
        for length in D.Length.allCases {
            for (baseline, hold) in [(130.0 as Double?, 50 as Int?), (nil, nil)] {
                let s = D.session(input(stage, baseline: baseline, hold: hold), length: length)
                let what = "stage \(stage.rawValue), \(length.rawValue) min: \(ids(s)), \(Int(s.seconds)) s"
                expect(s.seconds <= Double(length.rawValue) * 60, "fits its length; \(what)")
                expect(s.segments.first == D.opening && ids(s).first == Exercise.warmUpID, "opens with safety line and warm-up; \(what)")
                expect(ids(s).last == Exercise.coolDownID, "ends with the cool-down; \(what)")
                expect(ids(s).count >= 3, "has at least one exercise; \(what)")
                expect(Set(ids(s)).count == ids(s).count, "no repeats; \(what)")
                expect(Set(ids(s)).isDisjoint(with: D.excluded), "nothing excluded; \(what)")
                if stage.rawValue <= 3 { expect(Set(ids(s)).isDisjoint(with: D.reviewOnly), "resonance drills are review only; \(what)") }
            }
        }
    }
    let few = D.session(input(done: [Exercise.warmUpID, Exercise.coolDownID, "hums"]), length: .full)
    expect(ids(few) == [Exercise.warmUpID, "hums", Exercise.coolDownID], "only what's been done on the phone: \(ids(few))")
    expect(!D.canDrive(Exercise.holdID, input(hold: nil)), "no hold until one has been passed on the phone")
    let again = D.session(input(today: ["hums"]), length: .short)
    expect(ids(again).dropFirst().first != "hums", "done today goes last: \(ids(again))")

    group("Drive practice: notes")
    func tones(_ id: String, _ i: D.Input) -> [Int] {
        (D.segment(for: id, i)?.cues ?? []).flatMap { cue -> [Int] in
            switch cue {
            case .tone(let m, _): [m]
            case .glide(let m, _): m
            default: []
            }
        }
    }
    expect(Set(tones(Exercise.holdID, input(hold: 52))) == [52], "holds the note already passed")
    let mid = Note(frequency: 130).midi
    let glide = tones("slides", input())
    expect(glide.max()! - mid == mid - glide.min()!, "slides go as far down as up, whatever the goal: \(glide)")
    expect(tones("slides", input(baseline: nil)).isEmpty, "no baseline: no example tones")
    i = input(hold: 57); i.easingIn = true
    expect(D.holdNote(i) == LongBreak.easedTarget(57, baselineHz: 130), "eased hold after a long break")

    group("Drive practice: pausing and running over")
    let cues: [D.Cue] = [.say("a"), .wait(5), .say("b"), .tone(midi: 50, seconds: 3), .wait(5)]
    expect(D.resumeIndex(cues: cues, at: 1) == 0, "in a gap: back to its instruction")
    expect(D.resumeIndex(cues: cues, at: 4) == 2, "after a tone: back to its instruction")
    expect(D.resumeIndex(cues: cues, at: 2) == 2, "mid-instruction: says it again")
    expect(D.resumeIndex(cues: [], at: 3) == 0, "no cues")
    let full = D.session(input(.speech), length: .full)
    let last = full.segments.count - 1
    expect(D.next(after: 0, in: full, played: 10) == 1, "on schedule: next exercise")
    expect(D.next(after: 1, in: full, played: full.limit) == last, "over time: straight to the cool-down")
    expect(D.next(after: last, in: full, played: full.limit * 2) == last + 1, "after the cool-down: finished")

    group("Drive practice: wording")
    let segments = [D.opening, D.warmUp, D.coolDown] + Exercise.all.compactMap { D.segment(for: $0.id, input(.fineTuning)) }
    expect(segments.count >= 10, "every drivable exercise has a script, got \(segments.count)")
    var spoken = segments.map(\.title)
    for s in segments {
        for case .say(let text) in s.cues { spoken.append(text) }
    }
    spoken += [D.Availability.needsPhoneFirst, .sickDay, .resting, .capReached, .locked].compactMap(\.message)
    // Passengers can hear and see it, and nothing may ask the driver to look.
    let banned = try! NSRegularExpression(pattern: "\\b(goal|gender|female|male|femin\\w*|mascul\\w*|trans|woman|women|man|men|screen|score|watch|tap|yawn|close your eyes|[A-G]♯?[0-9])\\b", options: .caseInsensitive)
    for text in spoken {
        expect(banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil, "not for the car: \(text)")
    }
    expect(D.opening.cues.contains { if case .say(let t) = $0 { t.contains("eyes on the road") } else { false } }, "says eyes on the road")
}

// MARK: - Main

@main struct MappingTests {
    @MainActor static func main() {
        testNote()
        testZones()
        testResonance()
        testHeatmap()
        testGoals()
        testStrain()
        testExerciseLog()
        testProgression()
        testExercises()
        testSickDay()
        testLongBreak()
        testRegionalSpelling()
        testAccess()
        testDrivePractice()
        let r = Results.shared
        print("\n\(r.count - r.failures.count) of \(r.count) checks passed")
        for f in r.failures { print("FAIL \(f)") }
        exit(r.failures.isEmpty ? 0 : 1)
    }
}
