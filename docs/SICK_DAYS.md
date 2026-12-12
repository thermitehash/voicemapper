# Sick day mode (S20)

Colds, sore throats and blocked noses are common, and they hit voice training hard. Swollen vocal folds lower and narrow the range, and congestion changes resonance, so a sick week can look like going backwards. Sick day mode is for those days. The code is in `Analysis/SickDay.swift` and `UI/SickDayViews.swift`, and it's ported to Android.

## What it does
- **Turn it on:** from the Exercises tab ("Under the weather?") or Settings. Only the user decides.
- **Plan:** one gentle exercise, "Gentle voice for sick days" (straw phonation, easy slides within today's range, a soft hum, then rest). It has no pitch target and belongs to no stage, so it never appears in a normal plan. The full library stays open, with a "go easy" note on every other exercise.
- **Cap:** 10 minutes a day, or the user's own cap if that's lower.
- **Strain alerts:** judged against the first minute of that day's voice instead of the healthy baseline. A cold on its own doesn't set off alerts, but getting worse during practice still does. The sustained-high and loudness rules are unchanged.
- **Trends and progression:** sessions and exercises done in sick day mode are tagged `sick`.
  - They're left out of the History charts, the heat map, the Live overlay and all progression criteria (practice days, hold steps, resonance days, time in the goal zone).
  - The History session list still shows them with a cup icon. Swipe right on any session to mark or unmark it as a sick day; that also tags the exercises done during it.
  - Strain alerts during sick days still count for the safety check. That's the cautious choice: it can only hold a stage, never move one on.
- **Stage and hold step:** paused, not changed.
- **When to see a doctor:** the card always says to see one for pain, trouble breathing or swallowing, coughing up blood, or hoarseness lasting more than 4 weeks (Stachler et al. 2018). From day 14 the card puts this first.

## "Is your voice under the weather?"
After a session, the app asks once a day at most, and only when all of these hold:
- there's a baseline,
- the session had 30+ s of voice and was under 30% noisy,
- two or more of clarity (HNR/CPP), pitch steadiness (jitter) and loudness steadiness (shimmer) sat past StrainGuard's thresholds for the whole session.

It never turns the mode on by itself. **Pitch isn't used**, on purpose: a pitch below or above the baseline is exactly what some goals aim for, so it can't be a sign of illness without skewing the check towards one goal (data rule, `CLAUDE.md`).

## Back-to-baseline check
"I feel better: check my voice" runs a one-minute check: a comfortable hum, then two slow slides from the lowest to the highest easy note.
- **Range:** the 5th–95th percentile notes are compared with the user's usual practice range. That's the median p10 and median p90 pitch of their non-sick sessions in the 30 days before sick day mode began, and it needs 3 or more sessions. The bottom and top are reported the same way, with 1 semitone of slack at each end.
- **Clarity:** the check's quality medians against the baseline, using the same thresholds as the prompt.
- The user then picks "Back to my usual plan" or "Stay in sick day mode". If it looks back, the app suggests keeping the first day or two short.

## Evidence
| Part | Strength | Basis | Who was studied |
|---|---|---|---|
| Straw phonation, soft hums | Recognised clinical practice | Semi-occluded vocal tract exercises lower the effort and collision of voicing (Titze 2006); an RCT found SOVT practice helped (Kapsner-Smith et al. 2015) | Theory; adults with voice problems |
| Hydration | Research-supported (lab) | Systemic and surface hydration lower phonation threshold pressure and effort (Hartley & Thibeault 2014, review) | Mostly healthy adults in lab studies |
| Reduced voice use, lower cap | Recognised clinical practice | Standard vocal-hygiene advice during laryngitis; no trial of training during a cold | n/a |
| See a doctor after 4 weeks of hoarseness, or sooner with red flags | Clinical guideline | Stachler et al. 2018 (AAO-HNSF hoarseness guideline update) | Guideline for all adults |

No study has tested voice training during an upper respiratory infection, in any group. The exercise says so ("keeps your voice moving gently rather than training it"). The app makes no medical claims and doesn't diagnose illness.

## Limits and follow-ups
- The prompt thresholds are StrainGuard's, not tuned on real cold recordings. Device feedback from sick days would help.
- The usual range comes from practice sessions (speech and exercises). It's narrower than a full siren range, so the check is lenient by design.
- Pitch-based detection was left out to stay goal-neutral. If testers want it, compare against the user's own recent sessions, never a fixed direction.
