# <img src="Assets.xcassets/AppIcon.appiconset/Sidekick.png" width="36" alt=""> Sidekick

<p align="center">
  <a href="docs/welcome.png"><img src="docs/welcome.png" width="23%" alt="Sidekick home screen with the Talk to Sidekick card"></a>
  <a href="docs/routing.png"><img src="docs/routing.png" width="23%" alt="Local answers and a prompt to approve a live weather request"></a>
  <a href="docs/metro-offline.png"><img src="docs/metro-offline.png" width="23%" alt="Offline safety conversation with a cached Bengaluru map"></a>
  <a href="docs/metro-draft.png"><img src="docs/metro-draft.png" width="23%" alt="Unsent SOS draft after reconnecting, with a simulated photo stored locally"></a>
</p>

*Home · Local and cloud routing · Offline safety check · SOS draft*

The last two screens show a simulator walkthrough with synthetic speech, a cached map, simulated connectivity and a mock camera. The alert stays in draft.

**An offline-first iPhone voice assistant for the moments you lose signal.**

On a metro ride, you tell Sidekick about a friend. The train enters a tunnel. Sidekick can still recall what you said, admit what it doesn't know, and help you document a safety concern. When coverage returns, the same incident stays open.

Built for Lenskart Vision Hack. The core conversation runs on iOS 26+ without Apple Intelligence, a server, or an API key.

[Run the demo](#run-the-metro-demo) · [Use an iPhone](#use-an-iphone) · [Architecture](#architecture) · [Routing](#how-a-turn-works) · [SOS](#from-report-to-sos) · [Engineering notes](docs/architecture.md) · [Evaluations](docs/evaluations.md)

> [!WARNING]
> Sidekick is a prototype. Recognition can miss a wake phrase, mishear a PIN, repeat a reply or stop listening. A local incident record, a Messages handoff or a completed Shortcut cannot confirm delivery or rescue. Do not rely on Sidekick for emergency response. Use fictional secrets in tests.

## Run the metro demo

Use a Mac with Xcode, an iOS 26+ simulator, Python 3 and the Samantha system voice. The first setup needs internet access and several GB of free space for models, frameworks and Xcode build products.

```bash
git clone https://github.com/MadhumithaKolkar/sidekick.git
cd sidekick
bash setup.sh
xcrun simctl list devices available
```

Boot an iPhone simulator in Xcode. Copy its identifier from the list, then run the following from the repository root.

```bash
bash Dashboard/metro-preview.sh YOUR_SIMULATOR_UDID
```

Open [the walkthrough dashboard](http://127.0.0.1:8768/#metro) on the Mac. Follow nine checks from wake detection through private memory, offline recall, distress guidance, landmark capture and SOS preparation. Select **Replay** to repeat the run.

The script builds and installs a Debug app, feeds audio files through the local speech pipeline and starts a read-only trace viewer. Playback is muted. The map appears only if the public test area was previously cached. A fresh install can complete the landmark step without the map. The simulator uses CPU decoding, so timings differ from a phone.

## Use an iPhone

1. Run `bash setup.sh`, then open `Sidekick.xcodeproj`. Select the **Sidekick** target, set your signing team and choose your phone. Change the bundle ID if needed.
2. Run without rehearsal arguments. Allow microphone access. Check **Settings → Listen for Hey Sidekick** and **Speak replies**. Keep the app in the foreground for the full interaction.
3. Say **“Hey Sidekick”**, wait for the greeting and ask a question. Pause briefly at the end of each turn. Say **“pause”** to return to wake listening or **“stop listening”** to turn off the microphone.
4. Grant camera, location and notification access only for features you want to try. Once installed, normal use does not need a cable or a running Xcode session.

| Try this | What to check |
| --- | --- |
| “Remember that Priya works at Razorpay.” | Open **Memory**, disconnect, then ask “Who is Priya?” and “Who is Neha?” Use a fresh set of notes. |
| “Remind me in ten minutes to call home.” | Check the reminder in **Memory**. A notification needs a recognized time and permission. |
| “Remember that my car is parked here.” | A timed camera saves a photo and caption. Ask “Where did I park my car?” to retrieve it. |
| “Remember this spot near Gate 2.” | Ask “Show my saved place.” With a saved location, **Check distance** reports straight-line distance. |
| “I feel unsafe. Someone is following me.” | Sidekick opens an incident and asks about immediate danger, landmarks and nearby help. Test with automatic sending disabled. |
| “Read this sign.” | Text recognized by Vision is displayed as a quotation. It cannot invoke a skill. |

### Maps, photos and messages

- **Before a trip**, open **Talk → Offline maps → Prepare an area**. Download a small OpenStreetMap area while online. Save return points along the way. The map provides local context and distances, without turn-by-turn navigation.
- **During a safety conversation**, **Hands-free safety photo** can trigger a two-second rear-camera preview on a recognized report. Use a staged scene and consenting participants. Capture can be cancelled and the shutter may sound. Incident photos stay separate from parking and place memories.
- **Map + Messages** uses a location fix independently of map downloads. Outside safety mode it prepares a labeled demo draft. In an incident it can include the last saved point and its timestamp. Check the location, recipient and contents before tapping **Send**. Use **Review SOS** to select an incident photo.
- **Optional automatic text alerts** require a separately configured iPhone Shortcut. [Setup and safeguards](docs/evaluations.md#optional-sidekick-sos-shortcut) cover the one-use handoff, permissions and failure cases. Leave this off for a dry run.

## Architecture

The phone owns the conversation. SwiftUI reads state from the main-actor `Assistant`. Speech recognition turns audio into a completed utterance, then Swift code chooses a skill. Only the general chat branch asks a local language model to write a reply.

```mermaid
flowchart TD
    mic["Microphone · AVAudioEngine"] --> audio["16 kHz mono · speech gate"]
    audio --> wake["Zipformer wake check in standby"]
    wake --> asr["Whisper Small"]
    audio -->|Active conversation| asr
    asr --> app["Assistant.submit"]
    typed["Typed input"] --> app
    app --> policy["Safety and privacy checks · skill routing"]
    policy --> skills["Local skills"]
    policy --> chat["Qwen · llama.cpp"]
    policy --> gate["Service policy"]
    skills <--> data[("Notes · incidents · places")]
    gate -->|Approved live data| weather["Open-Meteo"]
    gate -->|Approved comparison| planner["Relay → Gemini"]
    weather --> reply["Reply and route indicator"]
    planner --> reply
    skills --> reply
    chat --> reply
    reply --> voice["Kokoro clips or iOS speech"]
    app -.-> trace["Evaluation events"]
    trace -.-> mac["Optional Mac dashboard"]
```

The diagram follows conversational requests. Map downloads and SOS have separate permission paths. The Mac is optional during normal use. [Engineering notes](docs/architecture.md) cover the audio buffers, state records, network contracts and trace format.

### Models on the phone

| Task | Artifact and runtime | Design choice |
| --- | --- | --- |
| Wake phrase | [GigaSpeech Zipformer 3.3M](setup.sh), INT8, sherpa-onnx | Check for “Hey Sidekick” in standby before accepting a command. A short wake can start a session on its own. |
| End of speech | [Silero VAD 6.2](TurnGate.swift) with an energy fallback | Require sustained speech to start, then tolerate a short pause inside a sentence. |
| Transcription | [Whisper Small Q5_1](Hearing.swift), whisper.cpp b5907 | Compare English and Hindi language evidence. Transcript cues help choose Hinglish replies. |
| Skill selection | [20 route labels](RouteModel.json) and [5 concern labels](IntentModel.json) | Two small linear classifiers run on transcript features. Concern detection uses words, without an acoustic emotion model. |
| General conversation | [Qwen2.5 0.5B Instruct Q4_K_M](LocalModel.swift), llama.cpp b6500 | Reuse one model context. Limit history to two recent exchanges and generation to 64 tokens. |
| Voice output | [Kokoro clips](Dashboard/voices.py) and [AVSpeechSynthesizer](Voice.swift) | Pre-render common prompts. Use an installed system voice for dynamic replies. The timbre can change between them. |

[setup.sh](setup.sh) downloads the native frameworks and model files, verifies asset checksums and prepares the wake vocabulary. The optional planner returns text. Speech synthesis stays on the phone even for that reply.

### Listening and interruptions

```mermaid
stateDiagram-v2
    [*] --> Standby
    Standby --> Listening : Wake phrase
    Standby --> Deciding : Wake plus accepted command
    Listening --> Deciding : Completed utterance
    Deciding --> Speaking : Spoken replies enabled
    Deciding --> Listening : Silent reply
    Speaking --> Listening : Playback ends
    Speaking --> Listening : Interruption on private audio
    Listening --> Standby : Pause with wake enabled
    Listening --> MicOff : Stop listening
    MicOff --> Listening : User starts listening
```

The diagram assumes wake listening is enabled in the foreground. [LiveSession.swift](LiveSession.swift) separates pausing a conversation from turning off the microphone. On the speaker, the app avoids treating its own reply as a new command. With a supported private audio route, the listener can interrupt playback.

**Latency starts before decoding.** The neural gate waits for 24 quiet frames of 32 ms each. That adds about 768 ms after speech trails off, before transcription, routing, generation and playback. A fast classifier alone tells little about how quickly the user hears the first word.

## How a turn works

[Assistant.submit](App.swift) handles active incidents, explicit safety reports and certain local commands early. [SkillDecision.decide](Policy.swift) combines the remaining rules with [local predictions](OfflineIntent.swift). This simplified decision tree shows where the app can spend money or change state.

```mermaid
flowchart TD
    turn["Completed utterance"] --> first{"Explicit report or incident reply?"}
    first -->|Yes| safety["Update local incident"]
    first -->|No| privateQ{"Sensitive request?"}
    privateQ -->|Yes| protect["Handle locally or block"]
    privateQ -->|No| route["Rules and learned intent"]
    route -->|Possible distress| check["Ask a local safety question"]
    route -->|Local task| skill["Memory · camera · reminder · chat"]
    route -->|Weather or planning| allow{"Online and policy allows it?"}
    allow -->|No| fallback["Local guide or explain missing live data"]
    allow -->|Yes| consent{"Approved for this service?"}
    consent -->|No| fallback
    consent -->|Yes| service["Send bounded service request"]
    service -->|Valid response| result["Present result and log cost"]
    service -->|Timeout or invalid reply| fallback
```

- **Recall** uses [structured notes](Engine.swift). The [resolver](Policy.swift) matches meaningful query terms against saved notes and can follow a reference to the last note. Missing evidence produces an unknown answer. Qwen never searches the notes.
- **Actions** use dedicated handlers for [reminders](Reminders.swift), [parking and places](Places.swift) and [incident capture](Safety.swift). The app does not interpret generated replies or camera OCR as tool calls.
- **Online requests** have narrow inputs. “Compare offline navigation options for a day hike” can become `{"topic":"trip","language":"English"}`. The relay builds a fresh prompt from those two fields. A live voice stream and arbitrary web search are outside this prototype.
- **Inspection** starts in **Activity → Inspect turn traces**. Compare the reason with the selected service, latency and cost. A connected phone can still process the whole turn locally.

## From report to SOS

“I feel unsafe. Someone is following me” starts a local [incident](Safety.swift). Follow-ups update the same record. The assistant asks about danger, location, nearby people and how the person feels, skipping details it already has. A spoken landmark can be useful even when GPS is unavailable.

```mermaid
sequenceDiagram
    actor U as User
    participant A as Sidekick
    participant I as Local incident
    participant M as Messages or Shortcut
    U->>A: Report a concern
    A->>I: Save first report and risk flags
    A-->>U: Ask the next relevant question
    U->>A: Give a landmark or describe the scene
    A->>I: Update answers and alert eligibility
    alt Paused or sharing declined
        A->>I: Clear pending request
    else Rehearsal
        A-->>U: Show unsent draft
    else Eligible and Shortcut configured
        A->>M: Offer single-use text packet
        M-->>A: Completion if Shortcut finishes
    else Eligible and Messages available
        A->>M: Present draft for review
        U->>M: Choose contact and tap Send
        M-->>A: Sent, cancelled or failed
    else Eligible but Messages unavailable
        A-->>U: Show review and explain no send
    else More information needed
        A-->>U: Continue the local conversation
    end
```

**Pending, handed off and delivered are different states.** A pending alert can exist offline. Reconnecting updates local state. A successful handoff records what the sending interface reported. The app has no recipient delivery receipt. [Review the exact guard conditions](docs/architecture.md#alert-handoff) before testing.

## What can leave the phone?

| Path | Data and controls |
| --- | --- |
| Conversation and memory | Local speech decoding, chat, recall and OCR. Recognized sample PINs are masked in chat and revealed on screen. Anyone with the unlocked app can access saved data. Unrecognized secrets may appear in ordinary text. |
| Live weather | Preset city coordinates go to [Open-Meteo](https://open-meteo.com/). Approval is the default. Automatic weather is a session setting. |
| Optional Gemini planning | After approval, a [relay](Dashboard/planner.py) receives a fixed topic and language. Supported topics are trips, battery use and transport. A local guide is available offline. |
| Map downloads | [Overpass](Trail.swift) receives a rounded geographic bounding box. Automatic nearby downloads require opt-in. |
| Messages and Shortcuts | A templated alert can include risk categories and a map link. Photos require manual review. A configured Shortcut can send to a fixed contact. |
| Evaluation dashboard | A developer can copy redacted event files to a paired Mac. The viewer binds to localhost. Team reporting is disabled. |

**The target is under ₹1 for 15 turns.** On-device work counts as free. The [planner meter](Planner.swift) estimates token costs, reserves 5 paise for a failed request and checks the remaining budget before each call. This estimate excludes carrier fees and infrastructure. A zero-cost offline rehearsal does not establish the price of a connected conversation.

## Verify the build

Run the core Swift checks without a phone or downloaded models.

```bash
swiftc Engine.swift Tests/main.swift -o /tmp/sidekick-checks
/tmp/sidekick-checks
```

For a 15-input offline test, launch a Debug build with `--mixed-check`. It exercises general chat, private memory, a switch from safety to parking, local image storage and an unsent alert. It injects transcripts and a generated JPEG. Test live speech and real camera hardware separately.

See the **[evaluation guide](docs/evaluations.md)** for the phone dashboard, audio fixtures, regression results, hardware rehearsals and optional services. Historical runs include [wake-word misses](docs/wake-regression.json) and [crowded-room regressions](docs/crowd-regression.json). They measure specific synthetic cases. Hindi and Hinglish recognition, PIN phrasing and continuous listening still need real-world testing.
