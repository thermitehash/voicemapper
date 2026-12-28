import Foundation
import SwiftData

/// One continuous stretch of capturing (Speak or Listen on, until both off).
/// Only summaries and per-cell voiced time are kept — never audio.
@Model
final class PracticeSession {
    var start: Date
    /// Wall-clock seconds capturing.
    var duration: Double
    /// Seconds with a voiced pitch reading.
    var voicedSeconds: Double
    var medianHz: Double
    var p10Hz: Double
    var p90Hz: Double
    /// Median resonance score (0–100); nil if no reliable readings.
    var medianResonance: Double?
    /// Voice-quality medians (S10); nil for older sessions or no readings.
    var quality: QualitySummary?
    /// Share (0–1) of voiced time with loud background noise; nil for older sessions.
    var noisyShare: Double?
    /// Recorded in sick day mode (or marked later in History): left out of
    /// trends, the heat map and progression (S20, docs/SICK_DAYS.md).
    var sick: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \GridCellCount.session)
    var cells: [GridCellCount] = []

    init(start: Date, duration: Double, voicedSeconds: Double, medianHz: Double,
         p10Hz: Double, p90Hz: Double, medianResonance: Double?) {
        self.start = start
        self.duration = duration
        self.voicedSeconds = voicedSeconds
        self.medianHz = medianHz
        self.p10Hz = p10Hz
        self.p90Hz = p90Hz
        self.medianResonance = medianResonance
    }
}

/// Voiced seconds spent in one grid cell (one semitone × one 5-point resonance
/// band) during a session. Feeds the S9 heat map.
@Model
final class GridCellCount {
    var pitchMidi: Int
    var resonanceBin: Int
    var seconds: Double
    var session: PracticeSession?

    init(pitchMidi: Int, resonanceBin: Int, seconds: Double) {
        self.pitchMidi = pitchMidi
        self.resonanceBin = resonanceBin
        self.seconds = seconds
    }

    static let resonanceBinWidth = 5.0
    static func bin(forResonance score: Double) -> Int {
        Int(min(max(score, 0), 99.999) / resonanceBinWidth)
    }
}

/// Medians of the voice-quality measures over a session or the baseline.
struct QualitySummary: Codable, Equatable, Sendable {
    var hnr: Double
    var cpp: Double
    var jitter: Double?
    var shimmer: Double?
    var level: Double
    var weight: Double

    init?(_ samples: [VoiceQuality]) {
        guard let m = VoiceQuality.median(of: samples) else { return nil }
        hnr = m.hnr; cpp = m.cpp; jitter = m.jitter; shimmer = m.shimmer; level = m.level
        weight = VoiceMapper.median(samples.map(\.weight)) ?? m.weight
    }
}

/// The user's own reference voice from a 30-second reading. One row;
/// re-recording replaces it. `quality` is the health reference for StrainGuard.
@Model
final class Baseline {
    var date: Date
    var medianHz: Double
    var medianResonance: Double?
    var quality: QualitySummary?

    init(date: Date, medianHz: Double, medianResonance: Double?) {
        self.date = date
        self.medianHz = medianHz
        self.medianResonance = medianResonance
    }
}

/// One finished exercise (S14). Feeds the progression criteria; unlike
/// `ExerciseLog` it keeps every day. Only summaries, never audio.
@Model
final class ExerciseResult {
    var date: Date
    var exerciseID: String
    /// Progression stage the user was in when it was done.
    var stage: Int
    /// Completed with no strain alert during it.
    var passed: Bool
    /// Seconds with a voiced pitch reading while it ran.
    var voicedSeconds: Double
    var strainAlerts: Int
    /// Hold drill target (MIDI); nil for other exercises.
    var targetMidi: Int?
    var medianHz: Double?
    /// p10–p90 pitch spread in semitones (intonation measure, PLAN §5).
    var semitoneRange: Double?
    var medianResonance: Double?
    /// Done in sick day mode: doesn't count towards progression (S20).
    var sick: Bool = false

    init(date: Date, exerciseID: String, stage: Int, passed: Bool, voicedSeconds: Double, strainAlerts: Int) {
        self.date = date
        self.exerciseID = exerciseID
        self.stage = stage
        self.passed = passed
        self.voicedSeconds = voicedSeconds
        self.strainAlerts = strainAlerts
    }
}

/// When a strain alert fired (S14). Strain holds the progression stage in place.
@Model
final class StrainEvent {
    var date: Date
    init(date: Date) { self.date = date }
}

/// Time spent in Drive practice (docs/DRIVE_PRACTICE.md). The mic is off, so
/// there's nothing else to keep. Counts towards the daily cap only: never
/// towards a stage, History or the trends.
@Model
final class DriveSession {
    var date: Date
    /// Seconds playing, without pauses.
    var seconds: Double

    init(date: Date, seconds: Double) {
        self.date = date
        self.seconds = seconds
    }
}

func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let s = values.sorted()
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
}

func percentile(_ values: [Double], _ p: Double) -> Double? {
    guard !values.isEmpty else { return nil }
    let s = values.sorted()
    return s[min(s.count - 1, Int((Double(s.count - 1) * p).rounded()))]
}
