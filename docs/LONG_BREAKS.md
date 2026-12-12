# Long breaks

People step away from voice training for all sorts of reasons: work, travel, surgery, burnout, or just life. Coming back should feel like picking up where you left off, not like being told off. This is how the app handles time away. The code is in `Analysis/LongBreak.swift`, with the stricter strain limits in `Analysis/StrainGuard.swift` (`Limits`), and it's ported to Android (`core/analysis/LongBreak.kt`).

## Principles
- **No guilt.** No streaks, no "you missed" wording, no welcome-back check-in and no refresher prompt. The last two were considered and rejected in design review because they feel guilt-inducing.
- **Quiet, not hidden.** The first days back are gentler, but the app says nothing about the gap. Everything that changes is visible where it always is (the warm-up's step timers, the hold target and its length).
- **Time away costs nothing.** Progression counts what was done, never the days in between.
- **Same for every goal.** Everything eases towards the user's own baseline, so it works the same way whichever direction their goal lies (data rule, `CLAUDE.md`). Readings are never changed.

## Ease-in
**When:** today is the first practice day after a gap of **21 days or more** (3 weeks) since the last practice day. Sick-day sessions and exercises don't count as practice, and nothing eases while sick day mode is on, because that mode is gentler already.

**How long:** the first **2 practice days** back. If day 1 goes well (no strain alerts that day), day 2 is back to normal. Today always counts as a practice day, so the answer doesn't change partway through the day.

**What changes:**
| | Normal | Easing in |
|---|---|---|
| Warm-up | 30–40 s steps (about 3 min) | Each step 1.5× longer (about 4 min) |
| Hold drill | 10 s holds × 3 | 7 s holds × 3 |
| Hold target | Stage 2 step, else goal midpoint, else baseline | Pulled a third of the way back towards the baseline note (for example 9 semitones away → 6). Unchanged without a baseline. The user can still pick any note with the stepper. |
| Strain: clarity (HNR, CPP) | 4 dB below reference | 3 dB below |
| Strain: jitter | > max(1.6×, +0.5) | > max(1.4×, +0.4) |
| Strain: shimmer | > max(1.5×, +2) | > max(1.35×, +1.5) |
| Strain: loudness | +10 dB (or −14 dBFS) | +8 dB (or −16 dBFS) |

The daily cap, the sustained-high rule and the plan's exercises are unchanged.

**Hold steps (stage 2):** a hold passed at an eased target isn't at the current step, so it neither moves the step on nor counts against it. The step is exactly where it was.

**Resonance:** the app has no resonance target inside exercises (the resonance drills show a meter, not a goal), so there's nothing to pull back there. The resonance goal band on the Live grid is the user's own, set by dragging, and the ease-in leaves it alone: moving it silently would fight their drag. If testers want the Live hints eased too, the clean way is to ease the hint only, towards the baseline resonance, and keep the drawn band.

## Trends and charts
History's pitch, resonance and vocal weight charts start a new line after any 21+ day gap between sessions, so a break shows as a gap, not as a slope across the time away. Sessions from the first days back are drawn like any other: the readings are real, and the data rule says they stay true.

## Progression
Nothing in progression decays with time:
- Stage practice days, warm-up days, hold passes, resonance days and reading days are all counted since the stage began, however long ago.
- **Stage 4** (goal zone share) used the last 7 calendar days, so a break emptied it. It now uses the last **7 practice days**.
- **Stage 6** ("Practised on N of the last 28 days") went back to 0 after a break. It now counts **12 practice days in the stage**.
- The safety checks (no strain or capped-out day in the last 3 days) are unchanged: time away can only make them pass.

## Audit (Dec 2026)
Searched iOS and Android for streaks, "missed", "haven't", "welcome back", "come back", "days since" and reminders.
- **Streaks and reminders:** none exist. There's no notification code at all. If reminders are ever added, they must be opt-in and neutrally worded (for example "Practice time, if you'd like"), with no counts of days missed.
- **Changed:** the warm-up banner "You haven't warmed up today" now reads "Start with the warm-up: a few minutes first protects your voice." Stage 4 and stage 6 wording no longer refers to "this week" or "the last 28 days" (above).
- **Kept:** "Rest is part of training. Come back tomorrow." on the daily cap. It's about rest, not absence.
- **Re-baseline** stays in Settings ▸ Re-record baseline only. The app never prompts for it, after a break or otherwise.

## Evidence
No study has tested how voice training should resume after a break, in any group. The 3-week threshold, the 2 days and the amounts above are cautious design choices, not evidence-based doses. The longer warm-up uses the same semi-occluded exercises as the normal warm-up (Titze 2006; Kapsner-Smith et al. 2015, adults with voice problems). The stricter strain limits only make alerts a little earlier; they can't hold anyone back for longer than two days.

## Limits and follow-ups
- Tune the threshold and amounts from tester feedback. A device test needs a 3-week gap, so it's easiest to check with a phone whose last session is old, or by changing the device date.
- The chart gap hasn't been checked on screen with real data yet.
