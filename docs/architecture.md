# Sidekick engineering notes

[README](../README.md) · [Reproduce the evaluations](evaluations.md) · [Alert handoff](#alert-handoff) · [Network contracts](#network-contracts) · [Trace format](#trace-format)

## Follow one utterance

Consider “Hey Sidekick, remember that my car is parked here.” The wake detector can open a session. It cannot authorize a camera capture. The transcript still needs to match a parking command, and the camera needs permission. If the wake is recognized alone, repeat the command after the greeting.

| Boundary | Input → output | Where to look |
| --- | --- | --- |
| Capture | Native microphone buffers → mono 16 kHz floating-point samples | [Voice.swift](../Voice.swift) and [MicrophoneStream](../Hearing.swift) |
| Endpoint | Samples → bounded speech window | [Hearing.swift](../Hearing.swift), `AudioWindow` and [TurnGate.swift](../TurnGate.swift) |
| Recognition | Wake candidate and speech window → accepted text | [SpeechBridge.c](../SpeechBridge.c), [Hearing.swift](../Hearing.swift), [LiveSession.swift](../LiveSession.swift) |
| Dispatch | Complete text and app state → local action or service proposal | [App.swift](../App.swift), `Assistant.submit` and [Policy.swift](../Policy.swift), `SkillDecision.decide` |
| Capture skill | Explicit parking request → photo and optional position | [Places.swift](../Places.swift), `Capture.match` and `Album` |
| Inspection | Decisions → typed JSONL events | [Eval.swift](../Eval.swift), `EvaluationFeed.emit` |

### Endpoint and wake detection

The microphone tap copies buffers for conversion away from the input callback. The same 16 kHz representation feeds the speech gate, keyword spotter and recognizer. The gate tracks speech onset separately from the end of the utterance.

| Gate | Start | End |
| --- | --- | --- |
| Silero, ordinary turn | 3 consecutive 512-sample frames at probability ≥ 0.50, with foreground speech | 24 consecutive frames below 0.32 or outside the foreground |
| Silero, interrupting playback | 6 consecutive frames at probability ≥ 0.75, with foreground speech | Same 768 ms quiet window |
| Energy fallback | 5 accumulated above-threshold frames at 320 samples per frame | 39 quiet frames, or 780 ms |

The foreground check uses recent room energy and a periodic-voice test. The neural path retains up to 8,192 samples of pre-roll to protect initial syllables. Both gates time out after roughly 25 seconds of active speech. The window drops timed-out turns to avoid acting on half a command.

In standby, the keyword spotter runs on an endpointed window. A short tail of less than 430 ms after the detected keyword can yield a wake alone. A longer tail goes through transcription and wake-prefix checks. Noise reduction and speed retries in the keyword path trade additional compute for recovery in babble. These checks can still miss a voice or accept background speech.

In automatic language mode, the native bridge compares English evidence with combined Hindi and Urdu evidence to select an English or Hindi Whisper decode. The app can then choose a mixed-language reply from the transcript. This limits the number of decodes per turn. Short commands and code-switching remain difficult.

## How the classifiers abstain

[train_intent.py](../Dashboard/train_intent.py) and [train_router.py](../Dashboard/train_router.py) fit multilingual ridge classifiers on examples and export integer weights. The phone loads the JSON files directly. No Python service runs during inference.

- [RouteModel.json](../RouteModel.json) covers 20 labels spanning safety, navigation, memory, comparisons, camera, utilities and chat.
- [IntentModel.json](../IntentModel.json) distinguishes threat, distress, memory, navigation and other. When concern is plausible but the situation is unclear, the app can ask a local check-in question.

[OfflineIntent.predict](../OfflineIntent.swift) lowercases and canonically composes the input. It builds a **set** of whole-word features plus character trigrams and four-grams padded with word boundaries. A repeated word contributes only once.

1. Abstain on input over 2,048 UTF-8 bytes, fewer than five known features or less than one-third vocabulary coverage.
2. Sum the matched rows for each label. Divide by `10,000 × √matchedFeatures` to undo quantization and normalize by input size.
3. Require a top score of at least **0.30** and a lead of at least **0.09** over second place. Otherwise return `uncertain`.

The margin measures separation between two scores. It has no probability interpretation. [Policy.swift](../Policy.swift) applies additional conditions to individual skills. An uncertain result can still leave a deterministic local command available. For a supported comparison, model agreement, connectivity, budget and approval all matter. A user request to stay offline suppresses the remote route.

### Local generation

[LocalModel](../LocalModel.swift) is a Swift actor that owns llama.cpp model and context pointers. It reuses the loaded weights, clears the context memory for each reply and rebuilds the prompt from a language-specific instruction, up to four recent chat strings and the new question.

| Limit | Value |
| --- | --- |
| Context and batch | 1,024 tokens each |
| Prompt buffer | 930 tokens |
| Per input or history string | First 240 characters, with the special-token opener stripped |
| Sampling | Greedy, up to 64 new tokens |
| Threads | 4 for generation and 4 for batch work |
| Simulator | GPU layers disabled |

Loading, tokenization or decoding failure can return no generated answer. There is no automatic cloud retry for chat. The text generator has no tool executor. The app handles memory lookup and safety prompts outside the model, so those skills can continue without successful free-form generation.

## State and storage

```mermaid
erDiagram
    Store ||--o{ Note : contains
    Store ||--o{ Log : records
    SafetyBook ||--o{ Incident : retains
    SafetyBook ||--o{ Checkpoint : tracks
    Incident ||--o{ IncidentEntry : collects
    Incident ||--o{ Checkpoint : locates
    Incident |o--o{ PhotoRecord : references
    Album ||--o{ PhotoRecord : indexes
    PhotoRecord {
        UUID id
        Date date
        Capture kind
        String caption
        Double latitude
        Double longitude
    }
    Incident {
        UUID id
        SafetyStep step
        Bool urgent
        Bool requested
        Bool paused
        Bool handedOff
    }
```

These are logical relationships across Codable records and files. The app does not run a relational database. A photo reference is a UUID. A parking photo can belong to the album without belonging to an incident.

| Application Support path in a normal session | Contents |
| --- | --- |
| `sidekick-v1.json` | [Store](../Engine.swift) with notes, settings, logs and a separate optional sample PIN field |
| `safety-sidekick-v1.json` | [SafetyBook](../Safety.swift) with incident entries, flags, photo references and checkpoints |
| `Snapshots/<id>.jpg` and `.json` | [Album](../Places.swift) image and metadata, including optional caption and location accuracy |
| `areas-sidekick-v1.json/` | [Map cache](../Trail.swift) with one JSON file per downloaded area |
| `reminders.json` | [Local reminders](../Reminders.swift) independent of notification permission |
| `AlertTransfer/` | One-use Shortcut packet |
| `SidekickTraces/<run>.jsonl` | Step-level evaluation events |
| `SidekickQuality/summary.json` | Rolling five-turn counters |

The app uses atomic writes and iOS complete file protection for these records, with append operations for later trace events. An unlocked app can still expose the contents. The sample PIN lives in the store as a string. Use fictional digits only.

**Recall example.** For “Who is Priya?”, [Router.resolve](../Policy.swift) removes stop words, normalizes known aliases and looks for a note containing all remaining terms, newest first. A pronoun follow-up restricts the search to the last referenced UUID. This makes retrieval inspectable but sensitive to paraphrases and transcription errors. A missing note should produce an unknown answer.

## Alert handoff

[Incident.hear](../Safety.swift) tracks danger → location → threat → scene → feeling → review. It can skip known steps. A first report is stored immediately. A recognized refusal blocks sharing, and a pause suspends the incident. A pursuit report can set `requested` when a landmark or checkpoint exists and urgency, scene information or the review step supplies additional context.

The eligibility predicate is `(urgent || requested) && !handedOff && sharingBlocked != true && !paused`. Eligibility alone does not send a message. The selected path also checks rehearsal mode, sensitive input, prior attempts and device capabilities.

| Path | Behavior | Evidence available |
| --- | --- | --- |
| Rehearsal | Prepare a draft locally | State and trace only |
| Messages | Open the system composer when available. Review the recipient and optional attachment before sending. | Composer outcome |
| Configured Shortcut | Pass text and optionally a map link to a user-configured Shortcut | Packet claim and completion if both App Intents run |

The Get action requires authentication. The Shortcut bridge uses file moves to prevent a second claim of the same pending packet. Each transition checks the original timestamp and incident ID. A packet at least 90 seconds old is rejected.

```mermaid
sequenceDiagram
    participant A as Sidekick
    participant F as AlertTransfer
    participant S as Sidekick SOS
    A->>F: Write pending packet
    A->>S: Open configured Shortcut
    S->>F: Get pending Sidekick SOS
    alt Fresh packet and claim succeeds
        F->>F: Move pending to claimed
        F-->>S: Return alert text
        S->>S: Send Message to fixed contact
        S->>F: Finish Sidekick SOS
        F->>F: Move claimed to done if still fresh
        A->>F: Check completion for this incident
    else Missing, expired or already claimed
        F-->>S: Reject claim
    end
```

A message could leave the device before the final action runs. Check Messages before retrying an incomplete handoff. See [Shortcut setup](evaluations.md#optional-sidekick-sos-shortcut).

## Network contracts

The path monitor and the simulated offline switch determine whether the app considers itself connected. An available path cannot guarantee a server response. The three HTTP clients reject redirects and use ephemeral sessions.

| Client | Request | Validation and failure behavior |
| --- | --- | --- |
| [WeatherService](../Policy.swift) | GET to the exact Open-Meteo forecast path, with preset city coordinates and current temperature only | 5 s timeout. A live reading needs a valid response. |
| [Planner](../Planner.swift) | POST to the configured relay with only `topic` and `language` | 10 s timeout. Accept HTTP 200, nonempty text, 1–512 input tokens and 0–192 output tokens. Fall back to a local guide on failure. |
| [Area](../Trail.swift) | Overpass query for roads and selected amenities within ±0.006° of a point, with bounds rounded to three decimals | 20 s timeout. Reject a body of 12,000,000 bytes or more, 2,000 or more elements, a server remark or missing usable geometry. |

Rounding the map bounds still discloses the approximate area to the map provider. The saved geometry is drawn locally. A recorded point and a downloaded map are independent, so a map request failure need not erase a landmark.

### Planning example and budget

```json
{"topic":"transport","language":"Hinglish"}
```

The [development relay](../Dashboard/planner.py) accepts only `trip`, `battery` or `transport` and `English`, `Hindi` or `Hinglish`. It rejects extra keys and expands the selected category into a fixed prompt for `gemini-3.1-flash-lite`. This keeps a transcript out of the request at the cost of losing details such as a specific route or schedule.

[Meter](../Planner.swift) assumes ₹100 per USD and token rates of $0.25 input and $1.50 output per million. With those assumptions, the largest accepted response costs **4.16 paise** at 512 input and 192 output tokens.

```text
estimated paise = (input × 0.25 + output × 1.50) × 100 × 100 / 1,000,000
admit request  = accumulated paise + 5 < 100
```

At 95 paise the next request is blocked. A failed attempt adds a conservative five-paise estimate. Provider invoices, map infrastructure and carrier fees are outside this meter.

## Trace format

[EvaluationFeed](../Eval.swift) creates one JSONL file per run. Every event includes `id`, `run`, `suite`, `time`, `step`, `kind`, `action`, `reason`, `online`, `route`, `status` and `costPaise`. Events can also include `ms`. The schema omits raw audio, transcript, coordinates and photo fields. Callers must keep the string fields limited to safe labels.

- Sort by `step` within a run. Compare `online` with `route` to distinguish connectivity from actual service use.
- The endpoint event reports the configured quiet interval. A turn timer may cover only policy or skill work. Playback callbacks cannot verify audibility. Measure end-of-speech to first audible reply separately on hardware.
- [LocalQuality](../LocalQuality.swift) counts completed live turns in disjoint windows of five. Local durations of 1,500 ms or more count as slow. Two failures or two slow turns trigger a finding. The app also compares consecutive windows for regressions in failure count, cloud use and slow-turn share.
- [The dashboard](evaluations.md#open-the-dashboard) reads evaluation artifacts on a Mac. The offline summary contains counters without transcripts or event IDs. No periodic team upload is configured.
