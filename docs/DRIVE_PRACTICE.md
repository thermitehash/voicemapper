# Drive practice (S23, iOS only)

> **Status:** built on `claude/project-thread-xfjl5l`, not merged (Heather's call, December 28, 2026). Needs a test in a real car.

The daily exercises as a spoken, listen-and-repeat session through the car's speakers. Hands-free as far as possible, with the microphone off throughout.

## Why the mic is off
- Apple's CarPlay Developer Guide (October 13, 2026): "In general, recording is not supported while in CarPlay." The exceptions are voice input in navigation and voice-based conversational apps.
- The app calls a recording noisy below 18 dB of voice over background. Measured in four cars with windows closed, normal speech was about 2 to 4 dB over the noise at 25 mph and below it at highway speed (CAVEMOVE, arXiv 2508.19691, Table II).
- So there are no readings, no strain alerts and no live grid. CarPlay can't show the grid anyway: only navigation apps draw their own view, and only a map.

## Rules (`Analysis/DrivePractice.swift`, tested in `Tools/MappingTests`)
- **Lengths:** up to 5 or 10 minutes, only if that fits the daily cap. If pauses or repeats stretch a session, it goes straight to the cool-down.
- **Contents:** safety line, warm-up, exercises, cool-down. Today's plan first, then earlier exercises; anything done today goes last.
- **Only what's been done on the phone** at least once, with real voice and no strain. The warm-up and cool-down are both needed before Drive practice opens.
- **Never in the car:** lighter ↔ heavier (easy to press, no strain watch), reading (needs eyes), sick-day exercise (needs a straw).
- **Review only, from stage 4:** forward ↔ back, vowel ladder.
- **Hold:** three 5-second holds on the last note passed on the phone.
- **Slides:** the same distance above and below the user's own baseline note, whatever the goal.
- **Not offered** in sick day mode, during a strain rest, past the cap, or when Exercises is closed after the trial. After a long break, only the short length is offered and nothing is said about why.
- **What it counts for:** ticks off today's exercises and uses daily-cap minutes (`DriveSession`). It never moves a stage, and isn't in History or the trends, because the app heard no voice. It doesn't count as a practice day for the long-break rules either.
- **Privacy:** passengers can see and hear it. Goals, note names, scores and gender words are never spoken or shown.

## Playing (`Audio/DrivePlayer.swift`)
- `.playback` with `.spokenAudio`, so calls and directions interrupt it. After an interruption it repeats the current instruction. If the car disconnects, it pauses.
- Car buttons: play/pause, next = skip, previous = this exercise again.
- Instructions use the iPhone's built-in voice. Exercise examples will be human recordings only (Heather, December 28, 2026); until they arrive the session uses words to repeat and practice tones made on the phone.
- The Siri phrase is "Start drive practice in VoiceMapper" (`App/DriveShortcut.swift`).
- Background audio is declared in `VoiceMapper-Info.plist`, which Xcode merges with the generated Info.plist.

## Test in a car (parked, or with a passenger running it)
- Siri starts it with the phone locked, including after the app was closed.
- Steering wheel buttons pause, repeat and skip.
- Directions and a phone call pause it, and it picks up again.
- Locked phone for a whole 10-minute session, including the quiet gaps.
- The car's screen shows only neutral titles.
- Radio comes back at the end. Same checks over plain Bluetooth.
- Afterwards, Listen and hear-yourself still work, and every mic is listed.

## Later
- **CarPlay icon:** needs Apple's CarPlay audio entitlement, which isn't guaranteed. Once VoiceMapper is a CarPlay app, Listen must not run while CarPlay is connected.
- Human example recordings, an optional Live Activity card, and Android.
