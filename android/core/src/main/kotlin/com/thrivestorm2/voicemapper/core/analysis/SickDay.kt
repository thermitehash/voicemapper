package com.thrivestorm2.voicemapper.core.analysis

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.max

/**
 * Sick day mode (S20, docs/SICK_DAYS.md). Port of iOS `Analysis/SickDay.swift`;
 * `ParityTest` checks the constants and wording against the Swift file.
 * Only ever suggested: the user turns it on and off. The prompt looks at
 * clarity and steadiness against the user's own baseline, never at pitch.
 */
object SickDay {
    /** When sick day mode began (seconds since 1970); 0 = off. */
    const val SINCE_KEY = "sickday.since"
    /** Start of the last day the "under the weather?" prompt showed (seconds since 1970). */
    const val PROMPTED_KEY = "sickday.promptedDay"

    const val CAP_MINUTES = 10
    const val LONG_ILLNESS_DAYS = 14
    const val HOARSENESS_WEEKS = 4
    const val PROMPT_MINIMUM_VOICED = 30.0
    const val PROMPT_MAX_NOISY_SHARE = 0.3
    const val USUAL_RANGE_DAYS = 30L
    const val USUAL_RANGE_MINIMUM_SESSIONS = 3
    const val RANGE_TOLERANCE = 1
    const val CHECK_MINIMUM_VOICED = 10.0

    fun isOn(since: Double) = since > 0

    /** The daily cap to use: the sick-day cap while it's on, else the user's own. */
    fun cap(normal: Int, since: Double): Int = if (isOn(since)) minOf(normal, CAP_MINUTES) else normal

    /** Day number in sick day mode: 1 on the day it was turned on. */
    fun day(since: Instant, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Int {
        val days = ChronoUnit.DAYS.between(LocalDate.ofInstant(since, zone), LocalDate.ofInstant(now, zone)).toInt()
        return max(1, days + 1)
    }

    /** Today's plan while sick: the gentle sick-day exercise only. */
    fun plan(remainingMinutes: Int): Progression.Plan {
        val gentle = Exercise.with(Exercise.SICK_DAY_ID) ?: return Progression.Plan(emptyList(), false)
        if (gentle.minutes > remainingMinutes) return Progression.Plan(emptyList(), true)
        return Progression.Plan(listOf(Progression.PlanItem(gentle, Progression.PlanItem.Role.STAGE)), false)
    }

    /** Ways a whole session's voice quality sits well off the baseline (StrainGuard's thresholds). */
    fun roughReasons(s: QualitySummary, b: QualitySummary): List<String> {
        val reasons = mutableListOf<String>()
        if (s.hnr < b.hnr - 4 || s.cpp < b.cpp - 4) reasons += "less clear"
        val j = s.jitter; val rj = b.jitter
        if (j != null && rj != null && j > maxOf(1.6 * rj, rj + 0.5)) reasons += "less steady in pitch"
        val sh = s.shimmer; val rs = b.shimmer
        if (sh != null && rs != null && sh > maxOf(1.5 * rs, rs + 2)) reasons += "less steady in loudness"
        return reasons
    }

    /** Whether a just-saved session should ask "Is your voice under the weather?". Only asks. */
    fun suggests(session: QualitySummary?, voicedSeconds: Double, noisyShare: Double?, baseline: QualitySummary?,
                 sickSince: Double, lastPromptDay: Double, now: Instant = Instant.now(),
                 zone: ZoneId = ZoneId.systemDefault()): Boolean {
        if (isOn(sickSince) || session == null || baseline == null) return false
        if (voicedSeconds < PROMPT_MINIMUM_VOICED || (noisyShare ?: 0.0) >= PROMPT_MAX_NOISY_SHARE) return false
        val today = LocalDate.ofInstant(now, zone).atStartOfDay(zone).toInstant().epochSecond.toDouble()
        if (today <= lastPromptDay) return false
        return roughReasons(session, baseline).size >= 2
    }

    val checkSteps: List<Exercise.Step> = listOf(
        Exercise.Step("Hum or say \"ah\" on an easy, comfortable note. Keep it quiet.", 15.0),
        Exercise.Step("Slide slowly on \"ng\" from your lowest easy note up to your highest easy note, then back down.", 20.0),
        Exercise.Step("Once more: low to high and back. Don't push for notes that aren't there today.", 20.0),
    )

    /** Median p10 and p90 pitch (Hz) of non-sick sessions in the 30 days before [before]; null with fewer than 3. */
    fun usualRange(sessions: List<PracticeSession>, before: Instant, zone: ZoneId = ZoneId.systemDefault()): Pair<Double, Double>? {
        val from = before.atZone(zone).minusDays(USUAL_RANGE_DAYS).toInstant()
        val usual = sessions.filter { !it.sick && it.start >= from && it.start < before }
        if (usual.size < USUAL_RANGE_MINIMUM_SESSIONS) return null
        val low = Stats.median(usual.map { it.p10Hz }) ?: return null
        val high = Stats.median(usual.map { it.p90Hz }) ?: return null
        return low to high
    }

    data class Recovery(
        val lowMidi: Int,
        val highMidi: Int,
        val usualLowMidi: Int?,
        val usualHighMidi: Int?,
        val missingBelow: Int,
        val missingAbove: Int,
        val qualityBack: Boolean?,
    ) {
        val rangeBack: Boolean? get() = if (usualLowMidi == null) null else missingBelow == 0 && missingAbove == 0
        val looksBack: Boolean get() = rangeBack != false && qualityBack != false
    }

    fun recovery(pitchHz: List<Double>, tick: Double, quality: QualitySummary?, baseline: QualitySummary?,
                 usual: Pair<Double, Double>?): Recovery? {
        if (pitchHz.size * tick < CHECK_MINIMUM_VOICED) return null
        val lo = Stats.percentile(pitchHz, 0.05) ?: return null
        val hi = Stats.percentile(pitchHz, 0.95) ?: return null
        val low = Note.fromFrequency(lo).midi
        val high = Note.fromFrequency(hi).midi
        val usualLow = usual?.let { Note.fromFrequency(it.first).midi }
        val usualHigh = usual?.let { Note.fromFrequency(it.second).midi }
        val below = usualLow?.let { max(0, low - it - RANGE_TOLERANCE) } ?: 0
        val above = usualHigh?.let { max(0, it - high - RANGE_TOLERANCE) } ?: 0
        val qualityBack = if (quality != null && baseline != null) roughReasons(quality, baseline).isEmpty() else null
        return Recovery(low, high, usualLow, usualHigh, below, above, qualityBack)
    }

    private fun s(n: Int) = if (n == 1) "" else "s"

    fun summary(r: Recovery): List<String> {
        val lines = mutableListOf("Today you reached ${Note(r.lowMidi).name} to ${Note(r.highMidi).name}.")
        if (r.usualLowMidi != null && r.usualHighMidi != null) {
            val usual = "${Note(r.usualLowMidi).name} to ${Note(r.usualHighMidi).name}"
            val b = r.missingBelow; val a = r.missingAbove
            lines += when {
                b == 0 && a == 0 -> "Your usual practice range ($usual) is within reach again."
                a == 0 -> "About $b semitone${s(b)} at the bottom of your usual practice range ($usual) isn't there yet."
                b == 0 -> "About $a semitone${s(a)} at the top of your usual practice range ($usual) isn't there yet."
                else -> "Your usual practice range ($usual) isn't all there yet: about $b semitone${s(b)} missing at the bottom and $a at the top."
            }
        } else {
            lines += "There weren't enough sessions from before you were unwell to compare your range with."
        }
        lines += when (r.qualityBack) {
            true -> "Clarity and steadiness are close to your baseline."
            false -> "Your voice still sounds less clear or steady than your baseline."
            null -> "Record a baseline in Settings to compare clarity next time."
        }
        lines += if (r.looksBack) "Ease back in: keep the first day or two short, and stop if anything feels scratchy."
        else "Give it a few more days of gentle practice before going back to your usual plan."
        return lines
    }
}
