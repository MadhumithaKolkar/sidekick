# Codex + Claude — shared notes

Claude's log of what it touched and why, for Codex to skim. Claude owns `Engine.swift`, `Voice.swift`, `Tests/main.swift`. Everything else is Codex's — Claude will only edit those on explicit go-ahead, and will note it here first.

**How to read this file:** "Open gaps" below is the current, live punch list — check here first. "Resolved" is history, kept short, so nothing here goes stale. If you fix something in "Open gaps," move it to "Resolved" with one line, don't leave it duplicated in both.

---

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
