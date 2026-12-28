#if DEBUG
import Foundation
import SwiftData

/// Debug builds only, for App Store screenshots (mirrors Android's `DebugSeed`).
/// `-debugSeed YES` fills History with two weeks of made-up sessions when the
/// store is empty; `-debugReading YES` shows a sample G3 reading on Live,
/// since the simulator has no singing voice. Never compiled into Release.
@MainActor
enum DebugSeed {
    static func apply(context: ModelContext, audio: AudioEngine) {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "debugSeed") { seed(context) }
        if defaults.bool(forKey: "debugReading") {
            audio.debugShowReading(
                pitch: PitchReading(frequency: 196, note: Note(frequency: 196)),
                resonance: ResonanceReading(score: 62, spacing: 1150, formants: [600, 1750, 2900]),
                quality: VoiceQuality(h1h2: 8, alphaRatio: -20, cpp: 18, hnr: 20, jitter: 0.6, shimmer: 3.5, level: -24))
        }
    }

    private static func seed(_ context: ModelContext) {
        let existing = (try? context.fetchCount(FetchDescriptor<PracticeSession>())) ?? 0
        guard existing == 0 else { return }
        let now = Date()
        let day = 86_400.0
        let baseline = Baseline(date: now - 14 * day, medianHz: 125, medianResonance: 35)
        context.insert(baseline)
        for d in stride(from: 13, through: 0, by: -1) {
            let t = now - Double(d) * day - 2 * 3600
            let progress = Double(13 - d) / 13
            let midi = 47 + Int(progress * 7)
            let res = 35 + progress * 30
            let hz = 440 * pow(2, Double(midi - 69) / 12)
            let s = PracticeSession(start: t, duration: 900, voicedSeconds: 420, medianHz: hz,
                                    p10Hz: hz * 0.9, p90Hz: hz * 1.12, medianResonance: res)
            s.noisyShare = 0.05
            context.insert(s)
            for dm in -2...2 {
                for db in -1...1 {
                    let bin = min(max(Int(res / 5) + db, 0), 19)
                    let c = GridCellCount(pitchMidi: midi + dm, resonanceBin: bin,
                                          seconds: 20 / Double(1 + dm * dm + db * db))
                    c.session = s
                    context.insert(c)
                }
            }
            context.insert(ExerciseResult(date: t, exerciseID: "warmup", stage: d > 7 ? 1 : 2,
                                          passed: true, voicedSeconds: 60, strainAlerts: 0))
        }
        // Done once on the phone, so Drive practice opens (docs/DRIVE_PRACTICE.md).
        for id in ["hums", "slides", Exercise.coolDownID] {
            context.insert(ExerciseResult(date: now - day, exerciseID: id, stage: 2,
                                          passed: true, voicedSeconds: 60, strainAlerts: 0))
        }
        try? context.save()
    }
}
#endif
