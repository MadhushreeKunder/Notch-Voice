# NotchVoice

Voice-controlled computer use for macOS, built on TypeSafe's **Jev**. Hold **Right-Option** and talk.
A pill drops out of the camera notch and shows what you're saying as you say it. The app acts
before you finish your sentence: say "Can you open up the Notes app for me and create a note that says
hello, this is a test". Notes opens when you say "Notes app", and the note is written as soon as you stop.

## How it works

1. **Live speech.** `SpeechAnalyzer` + `SpeechTranscriber` transcribe on-device. They report volatile
   (in-progress) text, and installed app names are given to the recognizer as hints.
2. **One Jev request for each transcript revision.** Updates are debounced by about 120 ms, and only the latest revision counts. Six questions are asked
   together over the same state, so they run in parallel ([speculative fan-out](https://docs.typesafe.ai/patterns/fan-out)):
   | question | type | used for |
   |---|---|---|
   | `target_app` | Choice over installed apps + `none` | which app to open |
   | `app_named` | Noul | has the app already been said? |
   | `action` | Choice over `ActionID` | what to do |
   | `request_complete` | Noul | has the speaker finished giving the details? |
   | `content` | Choice over transcript suffixes | the note or reminder text. Jev *selects* a span; it never writes text |
   | `volume` | Choice | volume change |
3. **Policy in code** ([Policy.swift](Sources/NotchVoice/Planner/Policy.swift)). The app is opened early
   when Jev is confident and the answer is the same on two revisions in a row, because opening an app is harmless. The action runs when you stop talking, or
   earlier once `request_complete` is high and you've paused for 500 ms. If you keep talking after a note was created,
   the same note is updated.
4. **Execution.** `NSWorkspace` opens apps. `osascript` handles Notes, Reminders and volume.

## Run

```sh
cp .env.example .env              # add your key from console.typesafe.ai (or set it from the … menu)
scripts/bundle.sh && open build/NotchVoice.app
```
On first launch, grant **Microphone**, **Speech Recognition** and **Accessibility** (needed for the global hotkey).
Also grant **Automation** for Notes and Reminders the first time each is used. The app is ad-hoc signed, so macOS may
ask for these permissions again after a rebuild. The Keychain may also ask again for access to the saved key.

## Tune with replay (no microphone, no side effects)

```sh
TYPESAFE_API_KEY=... swift run NotchVoice --replay fixtures/utterances.json
```
This prints Jev's answers for each revision, shows when the launch and action would fire, and checks the expectations in the fixture.
Live runs log to `~/Library/Logs/NotchVoice.log`, with latency and token counts for each call.

## Not done yet

- Open-ended requests ("write a poem in Notes", multi-step tasks) are recognised (`open_ended_task`)
  but not carried out yet. That's the Claude computer-use fallback.
- Note content is assumed to run to the end of what you say ("…that says X and then open Safari" puts
  "X and then open Safari" in the note).
