# VoiceMapper — project guide for Claude

iOS voice-training app (SwiftUI, iOS 17+, Swift 6). Fully local: no network code, analytics, or third-party SDKs.
Guiding principle: help the user reach *their* voice goal safely — no "correct" voice, strain prevention built in.
Data rule (Nov 2026): measurement, corrections and localisation stay true to the data and neutral between goals. A correction may move readings only because the measurement was wrong, never because of who the user is. Anything directional (hold steps, hints, plan wording) points only towards the user's own goal. Note which group (trans fem, trans masc, nonbinary, cis) the evidence comes from; see `docs/LOCALIZATION.md` §3.
Priority (Nov 2026): trans women are the main audience. Testosterone does much of the work for many trans men, and trans women have the most research. So feminising accuracy, exercises and device testing come first. Masculine, androgynous and custom goals stay fully supported, and readings are never skewed towards any goal.

Full approved plan: `docs/PLAN.md`. Approved screen wireframes: `docs/WIREFRAMES.md`. Progression system (S14): `docs/PROGRESSION.md`. DSP accuracy results: `docs/ACCURACY.md`. Launch markets, regional English and accent effects (S17): `docs/LOCALIZATION.md`. Sick days: `docs/SICK_DAYS.md`. Long breaks and the no-guilt rules: `docs/LONG_BREAKS.md`. iOS pricing (free, 14-day trial, one-time unlock) and App Store Connect steps: `docs/PRICING.md`. After any DSP or mapping change, run `Tools/DSPCheck/run.sh --test` and `Tools/MappingTests/run.sh`; both must exit 0.

## Working rules (Claude Pro budget, spread-out pace)
- One session = one row of the build table below. Stop at the session boundary.
- Read only the files the current session needs; don't re-scan the whole repo.
- At session start, run `git fetch && git branch -r` and check for an existing `claude/sN-*` branch for this session. Branches have been shipped to TestFlight before being merged, so the status table on `main` can be out of date.
- To screenshot the simulator, install from `TARGET_BUILD_DIR` (from `xcodebuild ... -showBuildSettings`), not from `find DerivedData`. There's more than one DerivedData folder, and the wrong one installs a stale build.
- Development happens on the user's Mac. Claude builds locally for the simulator and fixes errors before handing off:
  `xcodebuild -project VoiceMapper.xcodeproj -scheme VoiceMapper -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build`
  It can also launch the app and screenshot it with `xcrun simctl`. Device tests (mic, headphones, Bluetooth, Face ID) still need the user's iPhone.
- The iPhone gets builds through TestFlight (internal testing), not by cable — the user doesn't want Developer Mode on. To ship a build: bump `CURRENT_PROJECT_VERSION`, then `xcodebuild ... -configuration Release -destination 'generic/platform=iOS' -archivePath <path> -allowProvisioningUpdates archive`, then `xcodebuild -exportArchive` with an ExportOptions.plist (`method` app-store-connect, `destination` upload, `teamID` R6PF4UF778, `manageAppVersionAndBuildNumber` false — otherwise Xcode silently bumps the build number on upload).
- Commit + push at the end of every session, then update the status column below.
- Use Sonnet for routine UI sessions; Opus for DSP sessions (S3, S5, S6, S10).

## Android port (`android/`)
Native Kotlin/Compose port; see `android/README.md`. **iOS stays the source of truth**: never change the iOS app to suit Android. `android/core` mirrors `DSP/` and `Analysis/` line for line; after any iOS change there, run `cd android && ./gradlew :core:test --rerun-tasks` (`--rerun-tasks` matters: Gradle doesn't track the Swift files ParityTest reads, so a cached run can hide a parity failure; DSP + mapping suites, plus `ParityTest`, which reads the Swift sources and fails on unported wording or constant changes). Build output goes to `*/build.nosync` because Documents is iCloud-synced (iCloud duplicated build files and broke R8). Branch: `claude/android-N`.

| # | Session | Scope | Status |
|---|---|---|---|
| A1 | Port | `core` (DSP + analysis + test suites + ParityTest), full app: five tabs, onboarding, baseline, strain alerts, daily cap, progression, History, app lock | done (emulator only) |
| A2 | Play + hear-yourself | Privacy policy (`PRIVACY.md`), Play setup notes and store assets (`android/PLAY_SETUP.md`, `android/dist/`), hear-yourself (low-latency monitor, delay, voice level, Bluetooth banner), version 0.2 | done (hear-yourself untested on a phone) |
| A2b | Regional English | Ported from iOS S17 in S19: `RegionalSpelling.kt`, `rs()` for display strings, therapist directory per region; MappingTest lints `app/.../ui` for British forms outside `rs()` | done |
| A2c | iOS parity (S17–S19) | Everything iOS gained through build 49: S18 rhotic gate and high-pitch LPC blend, S19 evidence wording, full Rainbow Passage (baseline scrolls), onboarding nudges, Range dark-mode contrast, TalkBack grid state and goal actions (iOS VoiceOver parity); fixed dark mode showing a white background behind onboarding; Iceland therapist directory; version 0.3 (`versionCode` 3), `dist/VoiceMapper-android-0.3.aab` | done (emulator only) |
| A2d | Sick day mode | Port of iOS S20: `SickDay.kt`, `sick` flags, sick plan and cap, prompt, voice check, History marking | done (merged with S20; emulator not run) |
| A2e | Long breaks | Port of iOS S21: `LongBreak.kt`, `StrainGuard.Limits`, eased plan and hold target, chart gaps, progression windows, warm-up banner wording | done (emulator not run; compiles, suites pass) |
| A2f | iOS parity (to build 57) | Audit of everything iOS gained since 0.4: PR 40 review fixes, sick days, long breaks, results note and onboarding mic wording were already ported; added the two gaps: app lock prompts once per return to the app (not again after a cancel) and hides the recents thumbnail while on (Android 13+ `setRecentsScreenshotEnabled`, older `FLAG_SECURE`); grid trail off with Remove animations (iOS Reduce Motion). Version 0.5 (`versionCode` 5), the first Play upload with S20/S21 and the PR 40 fixes | done (suites pass; needs device test) |
| A3 | Device testing | First Play internal-testing release, fix what the device checklist in `android/README.md` turns up | in progress (0.5 on internal testing since Dec 12 2026; 0.5 live on Alpha since Dec 12 2026, after review; Alpha served 0.3 before that. Android matches iOS 1.0.2 (build 60) except the iOS-only trial, unlock and Redeem a code) |

**Next Android session (A3, continued):** Play app `com.thermitehash.voicemapper` (changed from com.thrivestorm2 before the first upload; Kotlin source packages unchanged), **paid $4.99**, category Health & Fitness, 18+. Internal testing has 0.5 (versionCode 5, Dec 12 2026); 0.3 was installed and working on the user's Moto G Play (first install showed "item not found" for a few hours: new-app propagation delay). Closed testing **Alpha** served 0.3 from Nov 27; 0.5 approved and live on Alpha Dec 12 2026. Countries AU/CA/IS/NZ/UK/US; opt-in link https://play.google.com/apps/testing/com.thermitehash.voicemapper (listed testers only). App pricing could not be set yet ("finish setting up your app"); retry after the review. Production needs 12+ testers opted in for 14 days. Check whether paid-app testers get charged. Testers: Galaxy A52 / Android 14 and Galaxy S22 / Android 16. Start by asking for the Settings ▸ Microphone line from each phone, the hear-yourself "Device delay" figure, and results from the README device checklist. Every new upload needs a higher `versionCode` (now 5; 0.5 is the first upload with sick days, long breaks and the PR 40 fixes). The Play "no debug symbols" warning comes from a pre-stripped androidx library `.so` and can't be fixed with `debugSymbolLevel`.

## Stack
SwiftUI · AVAudioEngine · Accelerate/vDSP · Swift Charts · SwiftData

## Xcode project notes
- Requires Xcode 16+. `VoiceMapper/` is a *synchronized folder*: any file added under it is compiled automatically. Do not edit `project.pbxproj` to add files.
- Info.plist is generated from build settings (`INFOPLIST_KEY_*`); microphone and Face ID usage strings are already set.
- Bundle ID `com.thrivestorm2.VoiceMapper`; signing is Automatic — the user picks their Team in Xcode.
- iPhone only, portrait only, iOS 17.0 minimum, Swift 6 language mode.

## Module layout
- `AudioEngine` — capture, hear-yourself output, route monitoring + Bluetooth banner
- `DSP/` — PitchDetector/PitchTracker (YIN), FormantAnalyzer/ResonanceTracker (LPC), VoiceQualityAnalyzer/VoiceQualityTracker (H1–H2, alpha ratio, CPP, HNR, jitter, shimmer, level), NoiseMeter
- `Analysis/` — NoteMapper, RangeTable, GoalRange, ResonanceGoal, GoalPreset, ResonanceScorer, VoicePerception, StrainGuard, HeatmapBinner, SickDay (S20), LongBreak (S21), Access (S22 trial/unlock rules)
- `UI/` — LiveView, GridView, RangeTableView, HistoryView, HistoryLayers, SafetyViews, BaselineView, HearYourselfSheet, SettingsView (+ ResearchSourcesView), ExercisesView, ExerciseRunView, SickDayViews (S20), AccessView (S22), OnboardingView, GoalPickerView
- `App/` — VoiceMapperApp (AppRoot: onboarding vs tabs, lock overlay), RootTabView, AppLock (Face ID / passcode), Purchases (S22, StoreKit 2)
- `Store/` — SwiftData models (sessions, grid-cell counts, baseline, goals)

## Build sessions
| # | Session | Scope | Device test | Status |
|---|---|---|---|---|
| S1 | Setup | Xcode project, app structure, tab bar with empty screens | App opens, tabs switch | done |
| S2 | Audio | Engine, mic permission, hear-yourself toggle, volume cap, delay slider | Hear yourself in headphones | done |
| S3 | Bluetooth | Route monitoring, "wired recommended" banner, headphones-only lock | Banner appears with AirPods | done |
| S4 | Pitch | Pitch detection + note label | Correct note when humming | done |
| S5 | Range table | Colour-coded range table, current note highlighted | Highlight follows voice | done |
| S6 | Resonance | Formant analysis + resonance score | "ee" vs "oo" changes score | done |
| S7 | Grid | Grid view, gender zones, live dot + trail | Dot moves as expected | done |
| S8 | Storage | SwiftData sessions + baseline recording | Data survives restart | done |
| S9 | History | History overlay, heat map, Today/Week/Month/All | Overlay + heat map correct | done |
| S10 | Safety | Weight/health measures, strain alerts, daily cap | Alert fires in strain test | done |
| S11 | Exercises | Exercise list, warm-up, cool-down, target-hold drill | Exercises completable | done |
| S12 | Setup & settings | Onboarding, goal picker, settings, Face ID, delete all | Clean install end to end | done |
| S13 | Polish | Praat accuracy check, accessibility, colour-blind palette, performance | Overall testing | done |
| S14 | Progression | Stages new learner → fine tuner, Today's plan, stepped hold target, ExerciseResult (see `docs/PROGRESSION.md`) | Plan adapts over several days | done |
| S15 | Verification | Automated accuracy tests: DSP pass/fail suite with tolerances, mapping-layer unit tests, real-voice reference set measured in Praat | Tests pass; real recordings within tolerance | done (real recordings pending) |
| S16 | Buffer | Bug fixes | — | in progress (build 46 uploaded for internal testers; more fixes from device feedback) |
| S17 | Localisation | Launch in US, Canada, UK, Australia, NZ (English only): regional spelling, professional names, therapist directories; accent analysis (`docs/LOCALIZATION.md`) | US/UK spelling and the right directory per region | done (build 47) |
| S18 | Accent calibration | Rhotic F3 gate; found and fixed higher voices reading up to 49 points too dark (pitch-blended LPC order); real-voice tests on Hillenbrand recordings; pitch-independence test; Android port. Accent offsets blocked on data (`docs/LOCALIZATION.md`, `docs/ACCURACY.md`) | Resonance reads alike across accents and pitches | done (build 48) |
| S19 | Evidence and Android spelling | Evidence notes name who each study covered (trans women for the resonance work); verified citations in `docs/LOCALIZATION.md`; "oo" and "ee" step wording; Android regional spelling, professional names and therapist directory (`core/analysis/RegionalSpelling.kt`, `rs()` in the app); full Rainbow Passage (346 words, scrolls on the baseline screen); onboarding goal and baseline buttons grey until done (still tappable); Range goal band and live-note highlight readable in dark mode; VoiceOver: grid reads position vs goal, swipe up/down sets the resonance goal (drag alternative), live readouts update while focused (Android TalkBack equivalent still to port) | None needed beyond the suites | done (build 49) |
| S20 | Sick day mode | Sick day toggle (Exercises, Settings), gentle sick-day exercise with no pitch target, 10-minute cap, strain judged against today's voice, `sick` tag on sessions and results (left out of charts, heat map, Live overlay and progression; mark/unmark in History), "under the weather?" prompt from clarity/steadiness only, back-to-baseline voice check (`docs/SICK_DAYS.md`); Android port | Prompt and check on a real cold; History swipe to mark | done (build 53; needs device test) |
| S21 | Long breaks | After 21+ days away, the first 2 practice days quietly ease in (longer warm-up, 7 s holds, hold target a third back towards baseline, stricter strain limits; day 2 normal if day 1 had no strain); no gap message, no welcome-back or refresher prompt; History charts break the line at a long gap; stage 4 zone share over the last 7 practice days, stage 6 counts 12 days in the stage; guilt-wording audit (`docs/LONG_BREAKS.md`); Android port | First days back after a real 3-week gap | done (PR #44, build 53; needs device test) |
| S22 | Free trial and unlock (iOS) | Free download, $0 "14-day Trial" non-consumable (start date from Apple's signed transaction, survives reinstall), $4.99 one-time unlock, restore; Live/Range/Exercises gated, History and Settings always open, never cut mid-session; no countdowns; privacy policy; App Store Connect steps (`docs/PRICING.md`). Android stays $4.99 paid | Trial, unlock and restore in TestFlight once the products exist | 1.0 (build 58) live Dec 13 2026 without its IAPs approved; 1.0.1 (build 59) opens everything if the store doesn't offer the trial, and carries the IAPs to review; 1.0.2 (build 60) adds "Redeem a code" for offer-code gifts |

## Launch markets (decided Nov 2026)
US, Canada, UK, Australia, New Zealand, plus Iceland (English listing, British spelling, Icelandic association's member list); English only. Copy is written in British spelling; anything with a regional word (see `Analysis/RegionalSpelling.swift`) is shown with `Text(regional:)`. `Tools/MappingTests` fails if a UI literal skips it. Shipped in iOS build 47 (S17); Android has it since 0.3 (`RegionalSpelling.kt`, `rs()`, linted by MappingTest).

## Next session: S16 Buffer, part 2 (Sonnet; Opus if a DSP fix is needed; build 51)
S18 is merged and in build 48. It changes resonance readings for higher voices a lot (darker → accurate), so tell testers what to look for in the next build's "What to Test": resonance on "ah"/"eh" at higher pitch, and whether the dot stays put while you only change pitch. Real-voice checks: unpack the Hillenbrand recordings (see `docs/ACCURACY.md` S18) and run `DSPCHECK_H95=<folder> Tools/DSPCheck/run.sh --test`.
S1–S15 are merged into `main`. TestFlight's latest build is 53 (S21 long breaks and S20 sick day mode on top of build 50; internal only; uploaded Dec 11 2026). External testers are still on build 45, pending Beta App Review.

**Start here:** ask the user for feedback from device testing of builds 45/46 and fix what they report. The checks to ask about are in the "What to Test" notes for 45: the plan changes over several days, the hold step moves after 2 passing days, high "ah" stays in the right octave, rough or creaky speech doesn't read an octave low, and "Why this exercise" is clear. If they've recorded the reference WAVs, run the real-voice comparison first.

**Done so far in S16 (build 46, internal testers only):**
- Exercises need real voiced time to count towards a stage. Before, guided steps could be tapped through silently and still counted as practice.
- The Intonation finish screen shows the semitone range, as its basis text promises.
- The stage 2 stepping note is hidden when no goal is set.
- History stage markers (dashed lines) on the pitch and resonance charts, read from `ExerciseResult.stage`. Not yet checked visually with real data.

**Open items:**
- **Real-voice reference set:** Praat is installed (`/Applications/Praat.app`), and the pipeline was tested end to end on text-to-speech clips. On a TTS "ee", F2 differed a lot (app 2841 vs Praat 2042 Hz). That's probably the TTS glide, but check F2 on the real "ee" recordings. If it fails, look at the formant numbering in `ResonanceScorer.assigned` and the Praat ceiling. The user records the WAVs listed in `Tools/DSPCheck/reference/README.md`, measures them with `measure.praat`, and runs `Tools/DSPCheck/run.sh --test`. Record the result in `docs/ACCURACY.md`. The WAVs are git-ignored; only `reference.json` is committed.
- **Device test of the S15 pitch fix:** check high "ah" sirens (370–480 Hz) and normal speech. Rough or creaky voice must not read an octave low.
- **SLP review** of `docs/EXERCISE_EVIDENCE.md`. Don't call the app "SLP-approved" until one has.
- **Before the larger external group:** use build 48 or later, not 45. Gate it on device testing of the progression for about a week, the real-voice comparison passing, and ideally the SLP review. The first external build needs Beta App Review (a beta description and contact email in App Store Connect).
- **Performance:** profile with Instruments on device if anything feels slow.
- **XCTest target:** optional, if the user wants tests in Xcode. The command-line suites already cover the scope.
- **Maybe later: version for non-iPhone friends.** Not scheduled; see the last section of `docs/PLAN.md` (preferred: web app, ~5–7 sessions). Revisit after S16.

**Notes:**
- The progression logic lives in `Analysis/Progression.swift`.
- New models: `ExerciseResult` and `StrainEvent`.
- Stage keys: `progression.stage`, `progression.stageStart`, `progression.holdStep`.
- Keep gender-related lists alphabetical.

**Debug helpers:** `-debugTab <live|range|exercises|history|settings>`, `-debugExercise <id>` (warmup, hums, slides, hold, forwardback, vowels, phrases, reading, intonation, weight, cooldown), `-debugOnboardingStep <0-5>`, `-onboarding.done YES`, `-display.colourBlindPalette YES`, `-progression.stage <1-6>`, `-debugRangeMidi <midi>` (highlights a Range row without singing), `-debugBaseline YES` (opens the baseline sheet from Settings), `-debugBaselineRecording YES` (its recording layout without a mic), `-goalLowMidi`/`-goalHighMidi <midi>`, `-debugAccess <notStarted|trial|ended|unlocked>` (trial/unlock screen without StoreKit).

**Wrap-up:** build for the simulator, run both test suites, bump to build 51, archive and upload, open a PR from `claude/s16-buffer-2`, merge it, then mark S16 done.
