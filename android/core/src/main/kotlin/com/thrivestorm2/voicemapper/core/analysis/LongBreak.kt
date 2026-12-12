package com.thrivestorm2.voicemapper.core.analysis

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/**
 * Long breaks (docs/LONG_BREAKS.md). Port of iOS `Analysis/LongBreak.swift`.
 * After 3+ weeks away, the first two practice days quietly ease back in: a
 * longer warm-up, hold targets pulled partway back towards the baseline,
 * shorter holds and slightly stricter strain limits. Nothing is shown about
 * the gap. Trends draw a break as a gap in the line, and progression never
 * counts time away against the user. Goal-neutral: everything eases towards
 * the user's own baseline, the same way for any goal.
 */
object LongBreak {
    const val GAP_DAYS = 21
    const val EASE_IN_DAYS = 2
    const val WARM_UP_STRETCH = 1.5
    const val HOLD_SHARE = 0.7
    const val PULL_BACK = 1.0 / 3.0

    /**
     * Whether today's practice eases back in. Today counts as a practice day
     * whether or not anything is saved yet, so the answer stays the same all day.
     * Day 1 back always eases in; day 2 too unless day 1 had no strain alerts.
     */
    fun easingIn(practice: List<Instant>, strainDates: List<Instant>, now: Instant = Instant.now(),
                 zone: ZoneId = ZoneId.systemDefault()): Boolean {
        val today = LocalDate.ofInstant(now, zone)
        val days = practice.map { LocalDate.ofInstant(it, zone) }.toSet().filter { it < today }.sorted() + today
        val back = days.indices.lastOrNull { it > 0 && isGap(days[it - 1], days[it]) } ?: return false
        val dayNumber = days.size - back
        if (dayNumber == 1) return true
        if (dayNumber > EASE_IN_DAYS) return false
        val firstDay = days[back]
        val wentWell = strainDates.none { LocalDate.ofInstant(it, zone) == firstDay }
        return !wentWell
    }

    /** From the stored models; sick days don't count, and nothing eases while sick. */
    fun easingIn(sessions: List<PracticeSession>, results: List<ExerciseResult>, strainDates: List<Instant>,
                 sickSince: Double, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Boolean {
        if (SickDay.isOn(sickSince)) return false
        val practice = sessions.filter { !it.sick }.map { it.start } + results.filter { !it.sick }.map { it.date }
        return easingIn(practice, strainDates, now, zone)
    }

    fun isGap(earlier: LocalDate, later: LocalDate) = ChronoUnit.DAYS.between(earlier, later) >= GAP_DAYS

    /** The exercise as run while easing in: a longer warm-up and shorter holds. */
    fun eased(exercise: Exercise): Exercise {
        val k = exercise.kind
        return when {
            k is Exercise.Kind.Guided && exercise.isWarmUp ->
                exercise.copy(kind = Exercise.Kind.Guided(k.steps.map {
                    it.copy(seconds = swiftRound(it.seconds * WARM_UP_STRETCH / 5) * 5.0)
                }))
            k is Exercise.Kind.Hold -> {
                val shorter = swiftRound(k.seconds * HOLD_SHARE).toDouble()
                exercise.copy(kind = Exercise.Kind.Hold(shorter, k.reps),
                    summary = exercise.summary.replace("${k.seconds.toInt()} seconds", "${shorter.toInt()} seconds"))
            }
            else -> exercise
        }
    }

    /** A hold target pulled a third of the way back towards the baseline note; unchanged without one. */
    fun easedTarget(midi: Int, baselineHz: Double?): Int {
        if (baselineHz == null) return midi
        val base = Note.fromFrequency(baselineHz).midi
        return midi - swiftRound((midi - base) * PULL_BACK)
    }

    /** A segment number per date (sorted ascending), starting a new one after each long break. */
    fun segments(sortedDates: List<Instant>, zone: ZoneId = ZoneId.systemDefault()): List<Int> {
        var segment = 0
        return sortedDates.indices.map { i ->
            if (i > 0 && isGap(LocalDate.ofInstant(sortedDates[i - 1], zone), LocalDate.ofInstant(sortedDates[i], zone))) segment++
            segment
        }
    }
}
