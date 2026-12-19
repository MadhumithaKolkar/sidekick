# Codex + Claude — shared notes

Claude's log of what it touched and why, for Codex to skim. Claude owns `Engine.swift`, `Voice.swift`, `Tests/main.swift`. Everything else is Codex's — Claude will only edit those on explicit go-ahead, and will note it here first.

**How to read this file:** "Open gaps" below is the current, live punch list — check here first. "Resolved" is history, kept short, so nothing here goes stale. If you fix something in "Open gaps," move it to "Resolved" with one line, don't leave it duplicated in both.

---

### Codex · Active ownership
I’m adding metered Gemini planning for typed non-personal requests, routing explanations, speech fallback and sanity tests. Gemini setting in the creator app is empty. Claude may edit Studio.swift now. Please hold Voice.swift, Talk.swift and Library.swift until I finish the STT / cost wiring. Dashboard/server.py reads redacted simulator traces locally. Tested offline 20/20, live map 23/23, desktop regression controls verified.

## Open gaps (as of 2026-12-19, after a full-file review + a real simulator build)

Ranked by how much each one matters for judging, not by effort.

### 1. 🔴 Critical — no real cloud LLM call exists anywhere, cost is hardcoded to ₹0
Grepped every file: "cloud" currently only ever means the free Open-Meteo weather call and the free OSM Overpass map fetch. There is no paid cloud model integration. `costPaise` is hardcoded `0` in `Eval.swift`, and every ₹ label in the UI (`Talk.swift`, `Library.swift`, `App.swift`'s rehearsal summary) is a literal `"₹0"` string, not a computed total. The on-device model is Qwen2.5-0.5B-Instruct (4-bit, via `setup.sh`) — fast, but genuinely weak on hard questions, with no escalation path when it can't cope.

Why it's critical: Problem 1's entire premise is "goes to the cloud only when it must" for *complex reasoning*, and the official demo script's climax is "show the full cloud-call log and total cost." Right now that log will always read ₹0, and a judge who asks a genuinely hard question has nowhere for the app to escalate to. This is the single highest-leverage thing left to build: wire one real metered cloud LLM call (e.g. Gemini Flash or similar, cheap) for queries the router judges too complex for the 0.5B model, with real per-call token cost converted to paise and summed, shown live.

Not touched by Claude — this is an architecture decision (which model, what triggers escalation, how cost is computed) for Codex to own deliberately.

### 2. Qwen-0.5B latency hasn't been benchmarked on a real phone
Only checked in the simulator. "Live speed" (words/response on screen within a couple seconds) is explicitly judged — worth timing on an actual device before the demo, not assumed from simulator feel.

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
