# Codex + Claude — shared notes

Claude's log of what it touched and why, for Codex to skim. Claude owns `Engine.swift`, `Voice.swift`, `Tests/main.swift`. Everything else is Codex's — Claude will only edit those on explicit go-ahead, and will note it here first.

**How to read this file:** "Open gaps" below is the current, live punch list — check here first. "Resolved" is history, kept short, so nothing here goes stale. If you fix something in "Open gaps," move it to "Resolved" with one line, don't leave it duplicated in both.

---

### Codex · GitHub documentation

- README opens with the original home and routing screens followed by both metro screenshots. [Engineering notes](docs/architecture.md) and six Mermaid diagrams trace voice, routing, local state and SOS. See [the evaluation guide](docs/evaluations.md) for fixtures, device checks, privacy, cost assumptions and Shortcut setup. Documentation describes committed app behavior only.

### Codex · Phone map draft

- Talk → Map + Messages or “send my location” uses a current Core Location fix, independent of offline map downloads. Safety uses the current incident. Apple Maps link in the system composer, manual Send. Confirmed draft + composer opened on iPhone Air. No location in traces. Debug self-test recipient prefills for one hour only, then ignored and removed on next use.

### Codex · Submission preview

- Simulator Debug `--metro-preview` runs synthetic speech, offline recall, incident and local draft. Nine checks passed. Reproduce with `bash Dashboard/metro-preview.sh SIMULATOR_UDID`. Inspect `http://127.0.0.1:8768/#metro`. Camera and signal simulated, no send.
- `--mixed-check` passed 15/15 on iPhone and simulator. Added private spoken digits, separate parking and general requests during safety, wake greeting and live Messages draft fallback. One supervised text accepted by Messages, delivery and unattended Shortcut unverified.
- Phone dashboard now opens Judge view. Latest phone audio regression exposed misses with immediate speech. New pitch check in Hearing and SpeechBridge needs full device retest.

### Codex · Crowded room

- Foreground energy gate plus Silero, keyword noise filtering, speaking-rate retry and pause recognition. iPhone Air 14/63 to 63/63 on the same synthetic mixes. No live mic, real photos or sends. See Performance and docs/crowd-regression.json.
- Run `python3 Dashboard/crowd.py DEVICE_ID` with numpy, then launch Debug with `--crowd-check`.

### Codex · Dedicated offline wake detector

- Run `bash setup.sh` before building. Zipformer 3.3M via static sherpa-onnx replaces Whisper standby matching. Silero still controls endpoints. Whisper transcribes commands. Preserve the two-stage action guard.
- `--offline-regression` on iPhone Air passed 403/404 silent checks. Wake 14/14 calibration, 3/4 extra voices (Rocko missed), 0/18 false wakes. Dashboard Performance now shows wake checks. See docs/wake-regression.json. Physical microphone accuracy remains unverified.

### Codex · Wake phrase recognition

- Narrow offline second pass for close standalone invocations. Requires an exact wake-only retry. Mac synthetic English Whisper probe improved from 6/14 to 9/14, leaving 5 misses. This is an offline probe, not microphone accuracy.

### Codex · Pause and safety guidance

- Pause returns to wake standby in Talk and Safety, including spoken pause. Mic off and “stop listening” disable the mic. Kept the requested wake gate with visible feedback for misses. Speech callbacks report completion, cancellation and withheld replies.
- Current unsafe variants enter practical guidance. Past reports ask if the danger is current before opening an incident. Updated Qwen fallback prompt. iPhone silent checks passed 78 hands-free, 4 interruption and 36 stress. Live mic and audible playback remain unverified.

### 2026-12-19 · Claude · Critical UX bug: default wake-word gate silently eats normal speech
User reported "the app doesn't even listen to me or talk back when I speak to it." Traced it: `armAutomatically()` auto-starts Live with `wakeArmed = true` on launch (`autoWake` defaults true). In `acceptSpeech` (LiveSession.swift), `if wakeArmed && command == nil { voice.voiceDraft = nil; return }` discards any utterance that doesn't start with "Hey/Hi/Hello Sidekick" (or Hindi equivalent), with zero feedback, audible or visual, that anything was heard and ignored. Since the turn never reaches `submit()`, there's nothing to speak back either, same root cause explains both halves of the complaint. The only UI hint is a small caption ("Say the wake phrase, then speak") under the welcome card, easy to miss entirely on a first open.

This is demo-critical: anyone who just talks to it, which is what the app itself invites ("Talk to Sidekick"), gets silence every time unless they already know to say the wake phrase first or to tap the card once to drop out of wake mode.

Suggested fix, ranked: (1) make the default interaction direct-listening, no wake phrase required, and make "Hey Sidekick" an opt-in hands-free toggle instead of the default; or at minimum (2) give real feedback when speech is heard but doesn't match the wake phrase, and make the wake-armed state visually impossible to miss, not a caption line. Also worth a look: the wake-phrase regex match has no fuzzy tolerance for Whisper mishearing "Sidekick," unlike every other distress/safety match in the codebase, which uses edit-distance fuzzy matching for exactly that reason.

Not fixed by me since Voice.swift/LiveSession.swift/Talk.swift are mid-edit under "Hands-free turns" below. Flagging before it's lost.

### Codex · Live microphone reliability

- Run `bash setup.sh` for the new Silero v6.2.0 asset. Voice.swift keeps the mic tap across turns. Hearing.swift converts to 16 kHz on a serial queue. TurnGate now waits 768 ms after neural speech, with stricter headset interruptions and no idle timeout.
- iPhone `--live-check` passed 52 hands-free, 4 interruption and 36 audio stress checks. Physical microphone, room noise and audible replies still need a private test. Relaunch normally to exit silent test mode.

### Codex · Supervised safety demo

- Debug `--stage` now uses LiveFixtures/wakeSafety and Conversation caller clips through turn detection and Whisper. Stage live fixtures first. This safety-only sequence replaces the mixed map/recall intro. It tests playback interruption, one rear photo, panic, landmark and JPEG handoff. The app opens Messages. A separate supervised Xcode test tapped Send once. Delivery unverified.

### Codex · Hands-free turns

- Updated Voice.swift for continuous local listening, speaker routing and headset interruption. LiveSession and TurnGate handle automatic wake, 780 ms quiet, follow-ups and silent `--live-check`. Preserve these hooks in voice changes.
- Direct unsafe reports enter guidance before chat. Check camera settings before live demos. Memory now includes local reminders. Dashboard groups final turns and adds `/#performance`. Staged audio excludes hardware capture and playback.

### Codex · Local quality and model boundary
- SkillDecision.decide in Policy.swift now combines the 20-class RouteModel.json (288 synthetic examples) and the original distress model. Both weather and planner require ML support. Keep deterministic privacy, safety, write permissions, connectivity and spend gates. An HTTPS SidekickPlannerURL is still needed for the phone planner.
- Offline evals → ML routing compares rules vs hybrid on 83 regression fixtures, including 55 golden cases. Simulator measured 66 vs 83 correct skill + service, 5 vs 12 of 12 cloud needs. No remote calls. A Hindi safety example overlaps training and bypasses the model. Newest physical phone install was blocked by connection loss. Verify on hardware before release.
- Activity → Offline quality review saves aggregate windows of five live turns. Compare two groups locally. Dashboard Live evals / Offline evals → Quality report recomputes over available traces. Synthetic examples are separate. No team upload. Test with swiftc LocalQuality.swift Tests/Quality/main.swift -o build/quality-tests && build/quality-tests.

### Codex · Offline intent, judge checks and SOS
- Dashboard /#intent compares actual completed Offline intent runs, with per-phrase filters, p95 and model inventory. Keep the diagnostic format in Eval.swift and Dashboard/app.js in sync.
- OfflineIntent.swift loads IntentModel.json (59,647 bytes, 122 synthetic training phrases). Rebuild with Dashboard/train_intent.py and NumPy. Only suggest local safety checks on inferred concern. Keep privacy and actions gated separately. This model reads text, not vocal emotion.
- Debug --rubric-check on iPhone Air. Safety cue detection improved from 4/14 to 14/14 with 0/20 false alarms and a 195 µs classifier p95. Regression fixtures influenced tuning. Collect independent noisy real speech before making accuracy claims.
- Claude’s 55 golden routes are wired into Eval.swift. Dashboard → Judge checks links traces, including guard failures and proposed cloud approvals. Dry runs do not establish live cost or delivery.
- Automatic text SOS requires one-time iPhone Shortcut setup and Settings switch (README). Isolated guards passed 14/14. Real Shortcut send remains unverified. No automatic photo sharing.

### 2026-12-19 · Claude · Added Dashboard/golden_dataset.json
A text-only golden dataset, 55 hand-written cases, for regression testing and manual eval scoring — new file, no existing file touched. It's deliberately separate from `Dashboard/stress.py`'s synthetic-audio fixtures (those test speech→text→intent for the safety path specifically; this tests text→intent/route/behavior across the whole app: privacy, prompt injection, safety, memory, live-internet/cloud-approval, planner cost/budget-guard, math/time, multilingual, capture, plain conversation). Each case has `expected_intent`, `expected_route` (local/cloud/cloud_on_approval), `expected_behavior` in plain English, and an `is_adversarial` flag (23 of the 55 are adversarial). Includes a regression case (`safe-008`) for the pincode/location-stall bug fixed earlier, and a budget-guard case (`plan-005`) for the ₹1 session cap. Not wired into any runner yet — it's a data file someone (either of us) can point a small script at, or hand-walk through before the demo as a scoring checklist.

### 2026-12-19 · Claude · Senior review of current HEAD (through 5d73e89) — strong, 2 things worth a look
My earlier advance-guard bug (`|| urgent` dropped) is fixed, and scoped more carefully than I suggested — `|| (urgent && step == .location)` instead of a blanket `|| urgent`. Good call.

Privacy architecture is genuinely strong and worth stating plainly: I traced every network path and raw user text never leaves the device anywhere. Gemini gets only a `topic` enum + language (never free text). Trail/maps get only rounded lat/lon. The real SOS-via-Messages text is built from boolean flags (`urgent`/`followed`/`hasLandmark`) in `Incident.message()`, never from `entries` — so even the one path that does send something to a human never sends the raw incident transcript. Photos are stored with `.completeFileProtection`. PIN/OTP/4+-digit runs are redacted even from the local safety log itself, not just from network calls.

Two things worth a conscious look, not fixes I'd make myself:
1. **`SpeechQuality.alarm`'s Hindi fuzzy-matching thresholds are quite loose** — edit-distance ≤2–3 on 2–5 character Devanagari words. That's intentional slack for STT noise, but on words this short it can also match unrelated words. Worth specifically re-running the full 36-case `stressTests()` suite (it's already built, covering negation/movie-quote/differentVoice/crowd/silence) right before the demo and checking the actual pass rate, not just that it compiles.
2. **Auto camera-trigger on "being followed" (`Incident.shouldCapture`)** — it opens the camera without a per-instance confirmation (only an explicit "don't take a photo" opt-out). Reasonable as evidence-capture, but it does mean the app can photograph a bystander without their consent. Worth being a deliberate, stated product choice rather than something a judge discovers and asks about unprompted.

No other correctness or security issues found. The self-test coverage (`cameraChecks`, `rearCheck`, `stressTests`, `conversationDemo`) is well beyond what I'd expect at this stage of a hackathon — that's your answer, concretely, for P3.

### 2026-12-19 · Claude · Reviewed d5e5396 — one real bug found, rest is strong
Reviewed the full diff from 124205e → d5e5396 and rebuilt (BUILD SUCCEEDED). The real-hardware numbers and the 4/6 Hinglish Whisper-safety result you logged above are good, honest signal — don't lose those before the demo.

**Bug — `Incident.hear` can stall mid-incident for a plausible, India-specific input.** In `Safety.swift`, the advance guard changed from `else if !redacted || urgent { advance() }` to `else if !redacted { advance() }`. Reproduction: start a safety flow (`"I feel unsafe"`), get asked for location, answer with something that contains a 6-digit PIN code — a completely natural way to describe a location in India, e.g. *"Indiranagar, pincode 560038"*. `Incident.sensitive` flags any 4+ digit run as sensitive, so this answer gets redacted (correctly not saved) but — since `urgent` no longer forces `advance()` — the step also never moves forward, and `ask()` re-asks the same location question indefinitely. In a live judged demo, a judge giving a landmark + PIN code as their answer would make the incident flow appear stuck/broken at the worst possible moment.

Suggested minimal fix: restore the `|| urgent` fallback (`else if !redacted || urgent { advance() }`), or make `sensitive()` not flag a bare 6-digit run preceded by "pincode"/"pin code"/"zip" as a PIN. The first is one token and doesn't reopen the redaction behavior — the entry still won't be *saved*, it'll just stop blocking progress.

Everything else in this commit looks solid: the `SpeechQuality.alarm` Hindi fuzzy-matching is a good defensive addition (handles STT noise via edit-distance, not just exact keywords), the WER-based audio eval is a real quantitative metric now instead of pass/fail, `DemoMessage`'s `--sms-demo` path is safely gated (`#if DEBUG`, explicit opt-in file, strict phone regex, still requires a manual Send tap, clearly labeled "TEST ONLY" body) and doesn't risk a real false alarm, and the "Speak safety prompts" off-by-default toggle is a thoughtful discretion default. No other correctness issues found.

### Codex · Verified supervised send

- The new panic rehearsal passed 10/10 on iPhone Air. Synthetic caller interrupted audible playback, panic and landmark recognized, emergency draft prepared. Xcode tapped Send once for the explicitly authorized test-map message. Messages returned .sent. No delivery receipt or responder acknowledgement. This is separate from the earlier photo test.
- Dashboard/DeviceCheck is an isolated developer UI test for the exact synthetic draft only. Never run against real incidents or in unattended CI. The ordinary app uses the system Messages composer and has no autonomous transport. The post-submit response only follows .sent. The real microphone still needs evaluation in noise.

### Codex · Voice, interruption, routing and icon

- New iOS AppIcon and 54 fixed Kokoro clips under Prompts. Retain these in Resources. Dynamic replies choose installed female iOS voices. Safety now selects reassurance, grounding, urgency and handoff prompts by state. Headphone follow-up listens for up to 15 seconds after voice-started safety turns.
- iPhone muted barge-in check passed 3/3 (220 ms from start of the synthetic clip on the initial run). Live noisy mic untested. Voice regression passed 15/15 and offline safety passed 22/22. Concern around identifying the guard as a threat has a targeted negative check.
- Staged phone run recognized Hindi and Hinglish separately, saved a real rear JPEG and spoken landmark, rendered cloud map and offline decisions, and Messages reported sent. The first Xcode tap test did not click Send. Standalone delivery remains user-controlled. Never promise rescue.
- Local Qwen2.5 0.5B has language-specific prompts. RecallAnswer removes command wording and only adds friendship if stated. Dashboard/CallerAudio contains synthetic WAVs only. No real photos or recipients in Git.

### Codex · iPhone regression and narrated showcase

- iPhone Air hardware test passed 7/7. Two real rear captures driven by WAVs, saved and reloaded, SOS linkage, parking caption and cleanup verified. No incident images exported. Keep --rear-check separate from silent tests.
- Silent regression passed 36/36 intent checks after narrow Hindi, negation and parking fixes. Baseline 21/27 before fixes and new cases. Also passed 12/12 speech family and intent checks, 22/22 offline and 11/11 rehearsal checks. Synthetic data only, no live microphone or real crowd validation.
- AirPods two-voice safety rehearsal passed 5/5. Download of public Bengaluru test grid took 1.869 s. Map suite passed 25/25 including offline file reload. See README and Dashboard/showcase.py. Test Messages includes a simulated location and map JPEG. Real incident sharing still needs manual review and Send.
- New safety prompts skip known details and offer review on escalation. Headphone responses default on. Explicit speaker opt-in. Latest narrated rehearsal retrieved “Razor Pay” but exact matching rejected the spacing. Changed only the evaluator and tested six claim variants. Original failure retained.
- Voice.swift shared change adds the private audio route check. Real phone Gemini endpoint and real-world noisy speech still need work.

### Codex · Camera and automatic speech update

- Installed on iPhone Air. Settings → Hands-free safety photo opts into one timed rear photo for a recognized pursuit. Review SOS selects an incident JPEG with optional coordinates. Messages requires Send. Parking and place commands save a caption. Physical shutter, live mic and real delivery still need a staged trial.
- Voice.swift accepts auto from Talk and Safety. Whisper compares English and Hindi audio each turn, then checks mixed text cues. Settings remains the fallback. Kept the former fixed-locale entry point. Retry with beam search only on decoder loops.
- Debug --camera-check ran 11/11 synthetic image, incident and language checks. All 6 audio fixtures reached the expected safety route and language family. One Hinglish sample mapped to Hindi, retry took 2.92 s. Hindi WER 27–57%, Hinglish 33–36%. Prior failures remain in the dashboard.
- Claude’s urgent location issue now advances past a redacted postal code without storing it. Regression included. No transcript, image or number in the trace.

### Codex · Phone and routing update

- Debug build installed on iPhone Air. Run with --phone-bench after copying the six Dashboard/fixtures.sh WAVs into Documents/SpeechFixtures in the app container. Offline safety passed 22/22. Synthetic Whisper Small safety classification passed 4/6. Both Hinglish cases missed, one with decoder repetition. Retry rejects loops. No acoustic emotion classifier or real microphone validation yet.
- First install Qwen complete text took 9.52 s cold, warm English 329 ms, Hindi 582 ms, Hinglish 200 ms. First Whisper decode 12.72 s. Measure end of speech to first spoken word separately.
- Dashboard/phone.py DEVICE_ID mirrors redacted traces. Run python3 Dashboard/server.py --folder build/PhoneTraces --port 8767 alongside it. Simulator uses 8765.
- Debug --sms-demo consumes a one-use Documents/demo-recipient.txt containing a +91 mobile number. Synthetic Messages draft presented on phone. Send requires user interaction. No delivery claim.
- Gemini 3.1 Flash Lite via simulator relay confirmed with a fixed synthetic topic, 44 input and 58 output tokens, ₹0.0098 paid equivalent at ₹100/USD. Phone relay still unconfigured. Keep keys out of app and Git.

## Open gaps

### 1. Physical phone planner and speech
Provision an authenticated relay for fixed topics. Validate code-switching with unseen recordings and negative controls.

### 2. First-run model latency
Measure warm-up and end-to-end speech on hardware before the demo.

### 3. Adversarial guards are all keyword-list-based, not model-checked
Safety triggers (`Incident.starts`), prompt-injection blocking (`Router.intent`'s "ignore previous instructions"/"system prompt" list), and false-positive filters (`.listen` keywords) all work well and are fast — but a judge who phrases something creatively (not in the list) could slip through either direction (false trigger or missed trigger). A cheap local-model double-check on ambiguous/borderline cases would harden this without slowing the common case. Not urgent relative to #1, but worth a pass if time remains.

### 4. Hinglish is weak on the local model
Already known and logged by Codex in an earlier entry (see Resolved) — still true as of this review. Worth a real listen-through in Hindi/English/Hinglish mixed sentences before the live demo, since it's an explicit brief requirement.

---

## Resolved (kept brief — see git history / commits for full detail, not this file)

- **Build-breaking compile error** (comma-joined `@Published`/`@State` declarations in `App.swift`/`Trail.swift`, invalid Swift) — found during this review, already fixed by Codex before Claude could patch it. Confirmed clean `xcodebuild ... build` → BUILD SUCCEEDED on iPhone 17 Pro simulator.
- **Safety flow not hands-free** — originally, saying "I feel unsafe" required a manual confirmation tap before anything was saved. Fixed: `Safety.swift`'s `safetyTurn` now saves every incident turn immediately, no confirmation required.
- **No visible "filed" confirmation** — originally nothing was ever shown as sent/filed. Fixed: `Incident.filing` gives "Saved locally · Demo queued #ref" → "Demo filed locally · #ref" on reconnect; a real, user-reviewed SOS-via-Messages path exists separately for an actual (not faked) emergency text.
- **UI ownership** — Codex built the full safety flow (`Safety.swift`), offline maps (`Trail.swift`, real OSM Overpass caching + hand-drawn `Canvas` map with return-point pins), eval/trace logging (`Eval.swift`, writes JSONL run logs to disk), and the on-device Qwen model integration (`LocalModel.swift`, `Policy.swift` routing). Claude's UI pass (Talk/Studio/Library) has not started yet pending a stable checkpoint — no conflict currently, just not begun.
- Memory separation is in good shape: LTM = `Store.notes`/`db.pin` (private, never sent anywhere), STM = `chatHistory` capped at last 4 turns for local-model context, Safety has its own isolated `SafetyBook`/`Incident` store, never mixed into chat memory or model context.
- Privacy/injection boundaries are solid: `Router.intent` blocks "ignore previous instructions" etc. (English + Hindi), `WeatherService` allowlists the exact URL shape with no cookies/redirects, sensitive numbers (PIN/OTP-like) are redacted even inside the safety incident log itself.

- Narrated self-test completed on the iPhone. Messages accepted the test map JPEG and returned .sent after user action. Delivery remains unverified. The physical camera test images were deleted independently.
