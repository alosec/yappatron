# Active Work

**Last Updated:** 2026-07-12

## SAG speaker-feedback guard and barge-in (2026-07-12)

Shipped across commits `a5fceaf`, `434b1f7`, and `b5e356a`.

- Yappatron detects the local `sag` process through macOS `libproc`; no wrapper,
  network service, or recurring shell subprocess is required.
- Mic capture now uses macOS Voice Processing I/O for hardware acoustic echo
  cancellation. The Mac exposes its processed stream as 48kHz/9-channel audio,
  so Yappatron explicitly takes the processed first channel before persistent
  16kHz resampling; generic 9-to-1 conversion produced silence during the first
  prototype.
- Voice processing uses the minimum available output ducking. Default ducking
  made SAG impractically quiet; minimum ducking was live-tested as acceptable.
- While SAG is active, low-level echo residual stays out of STT. A sustained
  near-field voice triggers barge-in, terminates SAG and its playback children,
  and passes the user's speech through.
- A rolling 300ms echo-cancelled pre-roll is replayed when barge-in fires so the
  first interrupted word is retained. This fixed the first-word clipping seen
  in the initial interruption prototype.
- Systems where Voice Processing I/O is unavailable retain the process-based
  hard gate with a 250ms tail instead of the original 1.6-second cooldown.

Validation: debug and release builds passed; process detection and descendant
termination passed synthetic checks; the capture decision passed deterministic
hold/barge-in/continuation checks; the installed app reported active acoustic
echo cancellation and stable 1600-frame/16kHz output; ordinary transcription,
playback leak suppression, output volume, interruption, and first-word pre-roll
were exercised live with repeated SAG playback. Alex accepted the final behavior
as good enough. Exactly one `/Applications/Yappatron.app` process was running.

## Local STT rewrite: Nemotron 0.6B + Silero VAD (2026-05-29, evening)

Shipped. Local mode no longer uses Parakeet EOU 120M. After live testing
showed the 120M model was fast but unpunctuated and only accurate when
yelling at it, and that the dual-pass approach (rewrite-after-finish) was
not what was wanted ("I wanted it instant"), the local provider was
rewritten end to end:

- **Model:** NVIDIA **Nemotron Speech Streaming 0.6B** via FluidAudio's
  `StreamingNemotronAsrManager`, 160ms cache-aware chunks, on the Neural
  Engine. Punctuates + capitalizes **inline as it streams** — no second
  pass. Live-tested as "extremely good," close to the OpenAI Live Transcribe
  feel the user loves, fully local.
- **VAD gate:** FluidAudio **Silero neural VAD** (`VadManager`, streaming
  `processStreamingChunk`, threshold 0.85). Nemotron fed silence
  hallucinates phantom phrases ("Thank you.", "you"). A hand-rolled RMS
  gate was NOT enough — the mic noise floor tripped it. Silero gates by
  learned speech probability: the ASR only sees audio between
  `.speechStart` and `.speechEnd`, and `.speechEnd` drives utterance
  finalization (replacing the old EOU model's built-in end detection).
- **Dual-pass removed** as the punctuation path. Code default reverted,
  key turned off.
- **Relabel:** backend "Local (Parakeet)" → "Local (Nemotron)" via a new
  `STTBackend.displayName` (rawValue kept stable so persisted prefs don't
  break). README + website copy updated; menu, footer, settings, and
  about strings now say Nemotron.

Gotchas hit and fixed:
- FluidAudio 0.14.7's Nemotron 160ms auto-download landed **incomplete**
  (only encoder+decoder, missing preprocessor/joint), causing "failed to
  load model." Fixed by fetching the full model set directly from
  HuggingFace into `~/Library/Application Support/FluidAudio/Models/
  nemotron-streaming/160ms/`. Worth pre-bundling or adding a complete-set
  check before relying on the in-app downloader.
- Text was **doubling** ("BroBro") — turned out to be **two app
  instances** running at once (a stray `open` + tmux launch), not a code
  bug. Always quit+pkill before relaunch; verify `pgrep -x Yappatron` == 1.

Validation:
- `./scripts/build-app.sh` clean; installed to `/Applications`, single
  instance relaunched.
- Live dictation: punctuation + capitalization inline, accurate at normal
  volume, no silence phantoms, no doubling. User confirmed "extremely
  good."
- Commit `5bc45de` pushed to `alosec/yappatron` main.
- Website rebuilt + deployed from **tiny-bat** to Cloudflare Pages
  (`yappatron.pages.dev`); live copy confirmed showing Nemotron.

Next A/B if ever needed: **Qwen3-ASR 0.6B** (same provider, ~one-line
swap) for even higher accuracy.

## Local STT upgrade: 160ms EOU stream + default punctuation dual-pass (2026-05-29) — SUPERSEDED

Superseded same day by the Nemotron + Silero VAD rewrite above. The EOU
160ms + dual-pass approach was committed (`36c7798`) but the dual-pass
punctuation path was the wrong UX (rewrite-after-finish, not instant), so
it was replaced. Kept here for history.

Acted on the long-standing "Model currency" item. The local instant
stream was Parakeet **EOU 120M at 320ms** chunks — fast but lightly
punctuated, which is exactly the weak spot. Shipped a low-risk upgrade
that keeps the EOU finalization architecture (green orb / auto-send /
diarization) intact:

- **FluidAudio 0.14.4 → 0.14.7** (latest release, 2026-05-19).
- **Local stream switched to the 160ms EOU variant** (`StreamingEouAsrManager(chunkSize: .ms160)`,
  `Repo.parakeetEou160`) for the lowest-latency "instant" feel.
- **Dual-pass refinement now defaults ON for local mode.** Finished
  utterances are re-run through Parakeet **TDT-v3** (`BatchProcessor`),
  which adds punctuation + capitalization. `enableDualPassRefinement`
  returns `true` when the UserDefaults key is unset; cloud backends still
  skip it via `returnsPunctuatedText`. The dev machine's previously-false
  key was flipped to true (`defaults write com.yappatron.app
  enableDualPassRefinement -bool true`).

Why not Moonshine? Research (onresonant Feb-2026 comparison, dicta.to
benchmark, NeMo docs) confirms Moonshine (245M, MIT, purpose-built for
streaming, low hallucination) is the best *streaming* local model in
2026, with Parakeet TDT v3 (600M, Apache-2) best for raw accuracy. But
Moonshine ships as PyTorch/ONNX/JS/MLX, **not** CoreML/FluidAudio. The
whole local pipeline is FluidAudio CoreML managers + EOU-callback
finalization, so Moonshine would mean a new MLX inference engine in Swift
plus a new VAD-based finalizer — a multi-day rewrite, not a quick
upgrade, and it would break the EOU flow. The 160ms-EOU + TDT-v3 dual-
pass path is the right "ship now" move. Nemotron streaming 0.6B /
Qwen3-ASR 0.6B (both now in FluidAudio 0.14.7, both punctuation-capable)
remain the next A/B candidates if we later add a VAD finalizer.

Validation:
- `./scripts/build-app.sh` — Build complete (70s), no errors.
- `./scripts/run-dev.sh` — installed to `/Applications/Yappatron.app`,
  relaunched, process confirmed running.
- Committed `36c7798` and pushed to `alosec/yappatron` main.
- Live dictation accuracy/punctuation confirmation still pending a user
  test pass.

## Deepgram latency tuning (2026-05-24)

Deepgram no longer waits on the old app-side complete-thought policy by
default. The Mac backend now uses `endpointing=650`,
`utterance_end_ms=1000`, a 900ms fallback EOU timer, and a 450ms
`speech_final` grace window. This keeps the faster feel while avoiding
the first live-test failure mode where immediate `speech_final` cut off
natural continuation phrases.

iOS Deepgram received the same endpointing values. Responsive mode now
uses a 900ms silence debounce and 450ms `speech_final` grace, while
conservative mode still respects the longer thought-pause setting for
webhook/return-sensitive delivery. iOS `finish()` no longer sleeps a
fixed 1.2s after `Finalize`; it completes on Deepgram's
`from_finalize` response with a short timeout fallback.

Validation:
- `./scripts/build-app.sh`
- `./scripts/build-ios.sh`
- Installed and relaunched `/Applications/Yappatron.app`
- Live user test confirmed Deepgram finalizes much sooner; follow-up
  live notes showed the instant-final version cut phrases too eagerly,
  so the current version keeps a small grace window.

Next slice: make partials appear faster. The likely first lever is the
4096-frame AVAudioEngine tap size in Mac mic capture and iOS capture.
Keep that separate from finalization timing.

Same live pass removed the remaining Mac typing backspace behavior:
`InputSimulator.applyTextUpdate` is now append-only, the old delete-key
helpers were removed, and AppDelegate only advances `currentTypedText`
when a partial/final/refinement update actually extends what was already
typed. Divergent recognition corrections are ignored instead of rewriting
the active input.

## iOS stabilization & next-phase scope (2026-05-10)

Long planning session after the Callie call. Pulled the iPhone app
direction into focus and named four concrete iOS items plus two
forward-looking directions. Captured here so they don't slip.

### Active iOS work

1. **Ambient listener is the primary mode.** Open the app, turn it
   on, get a diarized transcription right there. No setup flow gating
   it. The Full Send pass (2026-05-08) is the right base; the framing
   sharpens: this is an ambient listener first, with optional routed
   output downstream — not a webhook tool with a transcript view.

2. **Destination as a first-class concept.** Replace the current
   single "Webhook URL + bearer token" config with *named
   destinations* the user can toggle between: Zip (TinyFat agent),
   custom webhook, tmux-pane relay, etc. The mental model is "I am
   listening; this stream is currently going to <named destination>."
   Off by default; toggled per session.

3. **Diarization on iOS.** Port the hybrid Deepgram +
   FluidAudio voiceprint path from Mac. Today the iOS spike is
   Deepgram-IDs-only with a rename UI; voiceprint enrollment was
   deliberately deferred. With enrolled speakers the iPhone gets the
   same `[Alex]`/`[Callie]` quality the Mac has, which makes it real
   for meetings and calls.

4. **Bug: Local mode on iOS is janky.** Apple Speech now restarts
   recognition tasks across task endings, requests punctuation, and
   falls back to Apple's default path if on-device recognition is not
   available. Needs real-device validation before calling Local stable.

5. **Bug: Deepgram on iOS is too jittery — emits too quickly.** Patched
   on 2026-05-11: iOS now accumulates Deepgram `is_final` fragments and
   emits to outputs only after `UtteranceEnd`, `Finalize`, or a 2.75s
   silence debounce. This should match the Mac's complete-thought shape
   more closely.

6. **Keyboard bridge reliability.** Patched on 2026-05-11: the keyboard
   now reads a queue of pending Yappatron pasteboard chunks instead of
   only the latest chunk, so it should not drop earlier utterances when
   the keyboard was not visible at the exact delivery moment.

### Forward-looking iOS directions (captured, not active)

6. **Conventional chat experience with TinyFat agents.** iOS app
   conceptualized as a TinyFat *chat client*, not just a dictation
   surface. Likely pure Swift. Scope/shape TBD. The voice piece
   becomes one of several input modes inside a richer client surface,
   not the whole product.

7. **Voice call with your agent.** Live two-way voice conversation
   with a TinyFat agent (Zip, etc.). Shape TBD — no design yet. This
   is the "Jarvis-shaped" direction discussed in the same session.
   Captured as a known want; not on the near-term roadmap.

### Naming/branding (parked)

The Yapatron name fits a dictation tool. If the product becomes
multi-channel — voice + chat + call, with TinyFat agents as the
backing brain — the name no longer fits. TinyFat is the platform
brand and doesn't fit a consumer voice/chat client either. A new
proper-noun brand probably belongs on top of the iOS+Mac client
surface. Reference frame: Jarvis (Iron Man), KITT (Knight Rider) —
named, voice-first, acts on your behalf, ambient. No decision made
this session.

## Current Focus

**NEXT FOCUS: iPhone app efficacy and usability**

After the 2026-05-14 Mac diarization cleanup, return to the iPhone app.
The goal is to make it reliable enough for live use when the Mac app
cannot listen, especially around FaceTime's mic behavior. The next pass
should focus on practical efficacy and usability: webhook timing,
keyboard delivery confidence, visible pending/sent state, and whether
the app feels safe to use for live agent routing.

Known live-use issues to prioritize:
- iOS Deepgram now uses a conservative complete-thought policy and a
  webhook outbox, but it still needs real-device validation under live
  conversational pressure.
- iOS webhook streaming now mirrors the Mac append-only shape: stable
  transcript text streams forward during speech, then EOU sends only the
  missing remainder plus a suffix/submit event. Diarized attribution is
  a suffix line instead of a prefix.
- Issue #5 changed from follow-up to shipped implementation scope on
  2026-05-14: the iOS app now has product-facing phases (`Quiet`,
  `Heard you`, `Transcribing`, `Finalizing`, `Sending`) and the Deepgram
  backend locally gates mic buffers before opening a cloud stream.
  Quiet armed time no longer means endless Deepgram silence streaming.
- Same live-test pass tuned the iOS gate and delivery UX: speech onset
  now uses lower/adaptive RMS thresholds, final submit uses a slower
  conservative pause, the main live transcript is scrollable instead of
  truncated, a top-bar transcript history sheet exposes full sent text,
  and the app/keyboard bridge no longer polls the system pasteboard.
- Robustness matters more than new features until the delivery path is
  hard to lose data through.

**RECENTLY SHIPPED: OpenAI Live Transcribe STT backend + backend auto-restart**

Mac Yappatron now has a third STT backend: **OpenAI Live Transcribe** using
`gpt-live-transcribe`. The backend is selectable from the menu bar,
uses the same `STTProvider` interface as Deepgram and Local, stores its
API key in app preferences under the legacy-stable
`apiKey_OpenAI Realtime` key, and returns
punctuated text so dual-pass refinement stays local-only.

Important implementation detail: OpenAI realtime transcription WebSocket
sessions must connect with `wss://api.openai.com/v1/realtime?intent=transcription`.
Do **not** pass a `model` query parameter on the WebSocket URL for this
mode. The transcription model is configured inside `session.update` at
`audio.input.transcription.model = "gpt-live-transcribe"`. The model's
English hint uses `languages = ["en"]`; `gpt-live-transcribe` does not
accept the previous singular `language` field. The transcription delay is
`minimal` because Yappatron prioritizes immediate partial text. Opening a
regular realtime session and sending a transcription session update
fails with `Passing a transcription session update event to a realtime
session is not allowed`.

Shipped behavior:
- Adds `OpenAIRealtimeSTTProvider` with 16kHz Float32 capture to 24kHz
  mono PCM16 conversion for the Realtime API.
- Streams audio via `input_audio_buffer.append` and manually commits on
  local silence / explicit utterance finish because `gpt-live-transcribe`
  transcription sessions require manual commits when turn detection is
  null.
- Treats those provider finals as internal transcript segments. In always-on
  mode, adjacent segments remain one thought and Enter/webhook submission waits
  for a second 1.5-second grace period; push-to-talk submits on release.
- Treats transcript deltas as locked append-only text so the existing
  cloud typing path types live text instead of waiting for final
  completion.
- Adds **Set OpenAI API Key...** and **OpenAI Live Transcribe** backend menu
  entries.
- Backend changes now auto-restart Yappatron. This is still a restart,
  not true hot-swap.
- Local builds try a Keychain code-signing identity, Gatekeeper-check it before
  launch, and fall back to the previously working standard ad-hoc signature
  when the identity is missing or rejected. The installer quits, updates,
  verifies, launches, and health-checks the exact installed app path;
  first-time Accessibility approval triggers an automatic relaunch. The
  ad-hoc fallback can still require approval after later binary rebuilds.
- Rebuilt, installed, and launched `/Applications/Yappatron.app`.

Validation:
- `swift build`
- `swift build -c release`
- `./scripts/build-app.sh`
- Direct WebSocket smoke test against the stored key returned
  `session.updated` with the corrected transcription-intent URL.
- Live user test succeeded; OpenAI Live Transcribe transcribed speech through
  the installed app.

**RECENTLY SHIPPED: Input focus locking + UX hardening**

Yappatron now has an input focus locking MVP for multi-speaker / meeting-mode use. The user can designate the currently focused text input as the typing destination, and dictation writes are routed back to that destination even if the foreground app changes.

Shipped behavior:
- Captures the focused text input/window through Accessibility.
- Adds an input-focus-lock toggle shortcut and menu item.
- Routes streaming partials, finals, and dual-pass refinement edits through the locked destination.
- Briefly refocuses the locked destination for typing, then restores the previously frontmost app.
- If the locked target disappears, clears the lock and pauses instead of typing into the wrong app.
- Prevents the floating orb overlay from becoming the key window when shown.
- Adds a visible outline around the locked window and keeps it tracking window moves/resizes.
- Tracks the most recent text input so the menu item can lock the intended destination even after the menu opens.
- Changes the lock shortcut to `⌃⌥⌘L` and adds local/global key-monitor fallback in addition to Carbon hotkey registration.
- Adds a continuous bottom-line indicator style for the active display. It is driven by smoothed RMS audio amplitude from captured PCM buffers: silence/noise-gated input stays flat, louder speech adds more thickness and wiggle.
- Adds a short settle delay before auto-enter to improve Codex/paste-fallback behavior.

Validation follow-ups:
- Smoke-test the locked-window outline on multiple displays and with moved/resized windows.
- Bottom indicator live test passed: RMS-reactive motion hits the intended feel. Keep the current calibration unless future room-noise or subtle-speech tests prove otherwise.
- Re-test `Press Enter After Speech` in Codex. A 120ms settle delay was added before Return, but this still needs live confirmation.

Next iteration should prioritize any remaining reliability issues found in live use.

**Prior iOS spike state:** The iOS webhook streaming pipeline (server + DNS + Caddy + iOS scaffolding) is shipped and infrastructure-ready, but the iPhone-side build/install loop on Friday night did not converge into something usable in time for the Callie call. Right call was to stop, sleep, record the call with normal tools, and post-process audio later.

The infrastructure stays live (relay killed for the night, but DNS, Caddy entry, cert, and code all remain). A later session can pick this up with a clear head.

## Current State

### Mac app (main)

Speaker diarization shipped end-to-end with a hybrid architecture: Deepgram does word-level segmentation, local FluidAudio embeddings handle identity by matching against an enrolled-speaker registry. The override layer eliminates Deepgram's cross-speaker contamination on enrolled speakers; un-enrolled speakers fall through to Deepgram's IDs with the rename UI as backup.

Three modes available via menu:
1. Speaker Labels OFF — original dictation behavior
2. Speaker Labels ON, no enrolled speakers — Deepgram IDs surface as `[Speaker 0]`, rename via menu
3. Speaker Labels ON, enrolled speakers — embedding-based override active, `[Alex]`/`[Mom]`/etc. with high confidence

Speaker turns are separated by a plain newline (the only mode). Live
testing showed inline mode and the backslash+newline (Claude Code)
mode both behaved poorly in practice — terminals and Claude Code's
chat input both handle a real newline correctly, so the variant modes
just added confusion. The `LineBreakStyle` enum, the "Line Breaks
Between Speakers" menu, and the persisted UserDefaults key were all
removed.

Issue #2 fixed on 2026-05-14: the stray lowercase `a` before `[Alex]`
labels was the newline separator being typed through the generic
`CGEvent(keyboardEventSource:virtualKey:0)` path. Key code `0` is the
physical A key, so targets that ignored the Unicode newline payload saw
`a` before the next label. `InputSimulator.typeString` now routes
`\n` and `\r` through Return instead.

Issue #3 fixed on 2026-05-14: speaker labels are now append-only
suffixes instead of retroactive prefixes. Deepgram final chunks still
stream forward as normal text, then diarization appends exactly
`\n[Speaker]\n\n` at EOU. This avoids backspacing/replacing the
already-typed utterance just to add `[Alex]` at the front. Multiple
speaker runs in one finalized utterance append one bracketed sequence
line such as `[Alex -> Callie]`. Follow-up the same night: multiline
suffixes are pasted as text instead of emitted as Return keystrokes, so
chat inputs do not split the utterance and attribution into separate
messages. Second follow-up: when `Press Enter After Speech` is enabled,
the final auto-submitted utterance uses `\n[Speaker]` without the extra
two-newline separator, because there is no next utterance in that
message.

Validated easy-mode (quiet 1:1) cleanly. Hard-mode (3+ speakers, ambient noise) recoverable but not perfect — fragmentation is fine since override matches against voiceprint not ID, occasional phantom-speaker noise from overlap remains.

### Branches

- `main` — current shipped state
- `feature/speaker-registry` — original pre-STT embedding gate (dead, kept for reference only)
- `feature/local-segmenter` — experimental local-only diarization. FluidAudio segmentation was coarser than Deepgram's in our tests; reverted main, branch preserved for later evaluation if Deepgram regresses or a cloud-free path is needed.

### iPhone app

Native iOS project at `packages/ios/YappatronIOS` installed on the test iPhone via free Personal Team signing.

Latest UX direction: the first screen should be a minimal ambient
listening surface, not a setup or diagnostics form. The main view shows
one stateful listening indicator, a short phase label, a start/stop
button, a small destination strip, and a compact scrollable live
transcript when speech is active. Settings, credentials, speaker
renaming, keyboard setup, transcript actions, and delivery diagnostics
live behind the gear; full current/last-sent/delivery text is available
from the top-bar transcript button.

Current iOS output model:

- Local mode (Apple Speech) is a first-class source. It emits finalized chunks using a pause/debounce boundary, restarts recognition tasks across Apple Speech task endings, and can deliver those chunks to outputs.
- Deepgram mode still supports diarized runs and speaker naming. iOS now
  arms the microphone locally, tracks RMS speech activity, buffers a
  small pre-roll, opens Deepgram only after local speech onset, and
  finalizes/disconnects after the configured thought pause. Stable
  Deepgram final fragments stream to the webhook as append-only deltas
  during speech; EOU sends a final append payload with the Mac-style
  speaker suffix and submit newline.
- Outputs are configurable independently of the engine:
  - Webhook POST with optional bearer token.
  - Yappatron keyboard auto-insert via a queued tagged pasteboard bridge.
  - Optional return key after keyboard insertion.
- The webhook relay contract now prefers `append_text`:
  - `event_type: "stream_delta"` posts append-only text and `is_final: false`.
  - `event_type: "utterance_end"` posts the missing remainder plus `\n[Speaker]\n` (or `\n` when no diarized speaker is available) and `is_final: true`.
  - Legacy final-only payloads without `append_text` remain supported by the relay.
- Keyboard extension now polls while visible and inserts queued chunks once, instead of only exposing the latest chunk.
- Keyboard extension now has a Spokenly-style dictation flow: start dictation deep-links to the companion app, the app starts listening and publishes live state, the keyboard streams live transcript deltas into the active input, and the checkmark commits remaining text / requests stop.
- The keyboard bridge tags live state, finalized chunks, and keyboard commands separately; recording state expires if the app stops publishing heartbeats, so the keyboard should fall back to an honest "Start Dictation" state instead of pretending to record after iOS kills the app.
- Auto-start on app open is available for the "keep listening, keep sending" workflow, within iOS background-audio limits.

## What's Done This Session

### Append-only diarization label suffixes (2026-05-14)

Opened GitHub issue #3 and changed Mac diarization output from prefix
labels to suffix labels.

Old behavior:
- Cloud finals streamed into the destination as plain text.
- At EOU, diarization produced `[Alex] words...`.
- `YappatronApp.handleFinalTranscription` diffed plain text against the
  prefixed text, forcing backspacing/replacement of the already-typed
  utterance.

New behavior:
- Cloud finals still stream append-only as plain text.
- At EOU, diarization appends `\n[Speaker]\n\n`.
- The diff engine sees the already-streamed utterance as a common
  prefix, so it only types the suffix.
- Multiline suffixes are inserted via pasteboard text insertion, not
  Return keypresses. This keeps transcript text and speaker attribution
  in the same destination composer instead of sending two messages.
- `finishUtteranceTyping` no longer adds a trailing space when the final
  text already ends with a newline.

This keeps speaker attribution while preserving the "typed text should
not disappear under me" property. For multiple speaker runs inside a
single finalized utterance, the suffix uses a bracketed speaker sequence
such as `[Alex -> Speaker 1]`.

### Diarization newline input fix (2026-05-14)

Fixed GitHub issue #2, where Deepgram speaker labeling produced
`a[Alex]` at the start of labeled runs. Diagnostic logs showed the
diarized run text was clean, and live testing showed the first labeled
utterance after restart did not get the stray `a` while later labeled
utterances did. That pointed to the cross-utterance newline separator,
not Deepgram or hybrid diarization.

Root cause: `formatLabeled` prepended `SpeakerLabelMap.lineBreakSeparator`
before later labels, and `InputSimulator.typeString` sent that newline
through `typeChar`. `typeChar` builds Unicode key events using
`virtualKey: 0`, which maps to the physical A key on macOS. Some input
targets interpreted the event as `a` instead of a newline.

Fix: `InputSimulator.typeString` special-cases `\n` and `\r` and calls
`pressEnter()` instead of `typeChar`.

Validation:
- `swift build` passed.
- `./scripts/run-dev.sh` rebuilt, signed, installed, and launched
  `/Applications/Yappatron.app`.
- Live labeled utterance test no longer produced the leading `a`.

### iOS Full Send UX pass (2026-05-08, late night)

Shipped a comprehensive iPhone UX pass based on user feedback that the previous webhook flow was hidden behind Deepgram mode and did not feel like a usable always-send dictation surface:

- Reworked `ContentView` around a large "Start Full Send" / "Stop Full Send" control, visible output toggles, engine selector, live transcript, and delivery log.
- Webhook configuration is visible regardless of Local vs Deepgram engine. Local mode can now send to webhook too.
- Added `TranscriptOutputRouter`, `TranscriptOutputSettings`, and `TranscriptOutputEvent` to keep output delivery as a clear abstraction instead of wiring webhook and keyboard behavior directly into each recognizer path.
- Local Speech now schedules final-ish chunks via a 1.1s pause debounce and flushes on stop. This gives local mode an end-of-utterance approximation suitable for webhook/keyboard delivery.
- Keyboard payload metadata now includes "press return after insert"; the keyboard extension polls while open and auto-inserts new chunks once.
- Added an "Auto-start on app open" toggle for the full-send workflow.

### iOS webhook streaming spike (2026-05-08, very late)

Shipped a "Stream finals to webhook" mode for the Deepgram backend on
the iOS app, end-to-end:

- `DeepgramStreamingClient` flips `diarize=true` and parses the
  word-level array. Words aggregate into runs (one per speaker change
  inside a finalized turn) via a new `intoRuns()` extension.
- `WebhookClient` POSTs `DiarizedUtterance` JSON to a user-configured
  URL with optional bearer token. One retry on 5xx/network error,
  fail-fast on 4xx, ephemeral session.
- `SpeakerLabelStore` (UserDefaults-backed) tracks seen Deepgram
  speaker IDs and lets the user rename them inline. Renames flow into
  the next webhook payload's `speaker` field.
- `ContentView` adds Webhook URL field, bearer-token field, "Stream
  finals to webhook" toggle, success/failure counters, and a "Name
  Speakers" section that materializes once IDs are seen.
- Voiceprint enrollment (FluidAudio) deliberately deferred. The Mac
  has it; the iOS port doubles spike surface. Wire shape is validated
  with Deepgram-IDs-only first.

Server side: a separate `yapatron-relay` repo at `~/code/yapatron-relay`
runs on `tiny-bat` and pastes `is_final=true` utterances into a target
tmux pane. Bearer-authenticated, runs as `bun run server.ts` in tmux.

Public endpoint: **`https://tinyfat.sh/ingest`** — the `tinyfat.sh`
domain was migrated from Namecheap to Cloudflare DNS and reverse-
proxied via Caddy on the box. Bearer token at
`~/.config/yappatron/webhook-token` (mode 600).

End-to-end pipeline validated locally: `curl -X POST` → Bun server →
tmux paste-buffer → text appears in target pane. Smoke-tested into
the live Claude Code session at `0:1.1` and into a scratch bash
window at `1:1.1`. Public HTTPS test from internet → Caddy → relay →
tmux pane confirmed working before plug-in.

### Tier 1 hardening shipped to relay (2026-05-09 ~00:30)

Quick audit-then-harden pass on the relay before going to bed,
because a static-bearer-token endpoint that pastes arbitrary text
into a live Claude Code window is a real surface — anyone with the
token can effectively talk to Claude as if they were the operator.
Five additive controls, no UX cost:

- Per-IP token bucket. Capacity 30 burst, refill 2/s sustained.
  429s past the limit, audited.
- Sanitize text + speaker fields. Strip C0 controls (incl. \\n \\r
  \\t), DEL, C1 controls. Speech transcripts don't legitimately
  contain control bytes; anything that does is suspicious.
- Length caps: 2KB text, 64 char speaker, 8KB total body. Anything
  larger returns 413 and is audited.
- Authenticate `/health`. No public endpoint that confirms the
  service is live or leaks the tmux target name.
- Append-only audit log at
  `~/.local/share/yapatron-relay/audit.jsonl` with timestamp, event
  type, IP, and a sha256 prefix of pasted text (NOT plaintext) for
  forensic traceability without storing conversation contents.

Shipped as `d1736aa` on `alosec/yapatron-relay`. Each control was
smoke-tested locally before commit.

Tier 2 (HMAC body signing + nonce, replay-proof against token leak)
and Tier 3 #12 (pivot from "paste into Claude Code" to "write to
JSONL file, you tail it" — eliminates the remote-injection-into-AI
surface entirely) are noted as future work, not shipped tonight.

### iOS install + first-run friction (2026-05-09, late)

Real attempt to install and use the spike on iPhone before the
Friday→Saturday flip stalled out. The build/install/permissions/
backgrounding loop didn't converge into a working ambient-recording
experience inside the time window. No specific blocker captured in
detail — too tired to debug carefully, and a Friday-night panic
build is exactly the kind of thing that produces brittle work.

Decision: park the iOS path cleanly. Tomorrow's Callie call will
just use a normal recording (Voice Memos / Zoom built-in), post-hoc
transcription later. The spike's foundation stays:

- iOS app branch with `WebhookClient`, `SpeakerLabelStore`,
  `DiarizedUtterance`, ContentView fields, Deepgram `diarize=true`
- Public endpoint live at `https://tinyfat.sh/ingest`
- Hardened relay, code committed, token in place
- Caddy + DNS + cert all healthy

Restart point on the next iteration:
1. Reproduce the iOS build/install issue with rested eyes
2. Validate ambient-listening behavior (background audio, mic claim
   while another app is active, etc.) before adding any features
3. Decide between continuing to harden the network/auth path
   (Tier 2 HMAC) vs pivoting to Tier 3 #12 (file-based)

### State at end of session (2026-05-09 ~00:35)

- Relay process killed (`tmux kill-session -t relay`). Endpoint is
  inert until restart — Caddy will 502 anything hitting `/ingest`.
- DNS, Cloudflare zone, A record, Caddy block, Let's Encrypt cert
  all remain healthy.
- Bearer token still at `~/.config/yappatron/webhook-token` (mode
  600). Not rotated; no leak suspected.
- iOS code in `c91be75` (spike) + `4ac3ab1` (memory bank) on
  `alosec/yappatron`.
- Relay code in `934b085` (initial) + `d1736aa` (Tier 1 hardening)
  on `alosec/yapatron-relay`.

Restart command (when ready):

```bash
cd ~/code/yapatron-relay && \\
  tmux new-session -d -s relay 'TMUX_TARGET=0:1.1 bun run server.ts'
```

### Live call test (2026-05-08, late evening)

Tested the system-audio-capture build against an actual FaceTime
call. Result: not just the documented "ScreenCaptureKit can't see
FaceTime's audio" issue — **FaceTime appears to hijack the mic input
device entirely while the call is active.** With Yappatron running
and a FaceTime call up, the orb never appeared and no transcription
occurred at all, even though the app was running and the mic
permission was granted. The mic input itself was being claimed by
FaceTime in a way that left Yappatron with no signal to process.

Operational fallout for tomorrow's Callie call (Sat May 9, 11am):

- FaceTime is out as the call mechanism for any session where
  Yappatron is in the loop. Will use **Zoom or Google Meet** instead.
- Whether the dedicated Screen Sharing app (the one that allows
  remote control, separate from FaceTime's built-in screen share)
  has the same mic-hijack problem is **not yet tested.**
- Browser-based meeting tools (Google Meet in Chrome) are the most
  likely path to "Yappatron + call audio + remote viewing all work
  at once," because the system-audio capture spike showed browser
  audio captures cleanly. Worth validating before the call.

This is a meaningful posture change: the previous assumption was
"FaceTime is degraded for system-audio capture." The actual
behavior is "FaceTime is incompatible with Yappatron entirely while
active." Document and route around it.

### Line break simplification (2026-05-08, evening)

Stripped the `LineBreakStyle` enum entirely. Inline (no break) was a
useless default — runs from different speakers blended together. The
backslash+newline "Claude Code" mode also turned out wrong: in Claude
Code's chat input `\<Enter>` doesn't reliably produce a soft line
break the way it does at a raw terminal prompt. Plain newline works
correctly across TextEdit, Notes, terminal, *and* Claude Code, so it
became the only mode. Menu submenu and the persisted UserDefaults key
both removed. Code is meaningfully smaller now.

### Diarization (2026-05-08)

- ✅ **Deepgram `diarize=true`** — word-level speaker tags + start/end timestamps in WebSocket responses
- ✅ **Word-level run aggregation** — consecutive same-speaker words merged into runs with start/end timing
- ✅ **`SpeakerLabelMap`** — UserDefaults-backed `[Int: String]` rename map, seen-IDs tracker, enabled flag
- ✅ **Always-label every utterance** — within-utterance same-speaker dedup preserved, cross-utterance label restart applied
- ✅ **Enrollment registry** — `~/Library/Application Support/Yappatron/enrolled-speakers.json`, JSON-backed `EnrolledSpeaker` records
- ✅ **`SpeakerEmbedder`** — actor wrapping FluidAudio's `extractSpeakerEmbedding` with one-time model load
- ✅ **`EnrollmentRecorder` + `EnrollSpeakerWindow`** — 10s capture flow with floating progress window
- ✅ **`HybridDiarizer`** — per-run override pass; cosine distance against registry, threshold 0.45, min run 0.3s
- ✅ **`StreamAudioBuffer`** — long-lived rolling audio buffer anchored to Deepgram's t=0 for run-slicing
- ✅ **Race fix** — `handleFinalTranscription` awaits the in-flight override task before emitting, so typed text reflects override decisions
- ✅ **`HybridDiagLog`** — append-only diagnostic log of per-run distances and override decisions for debugging
- ✅ **Menu wiring** — Speaker Labels toggle, Name Speakers submenu, Enrolled Speakers submenu (Deepgram-backend gated)
- ✅ **FluidAudio bump** — 0.9.1 → 0.14.4 for Swift 6.3 compatibility, two API call sites updated

## Next Priority

### Input focus locking — P0

See "Current Focus" above. Open design questions to be resolved before implementation.

### Model currency

**Updated 2026-05-29 — partially shipped.** Now on FluidAudio **0.14.7**.
Local stream moved from Parakeet EOU 120M @320ms to **@160ms**, and
**TDT-v3 dual-pass is the default** for local mode (adds punctuation +
capitalization). See the dated session note at the top.

Still open as next A/B candidates, both now wrapped in FluidAudio 0.14.7
and punctuation-capable but lacking built-in EOU (need a VAD/silence
finalizer to slot in without breaking the green-orb flow):
- `StreamingNemotronAsrManager` (Nemotron streaming 0.6B, 560/1120ms
  cache-aware chunks).
- `Qwen3AsrManager` / `Qwen3StreamingManager` (Qwen3-ASR 0.6B, f32/int8).

Out-of-pipeline option: **Moonshine** (245M, MIT, best 2026 streaming
model) — would require a new MLX/ONNX Swift inference engine + VAD
finalizer. Apple's SpeechAnalyzer (macOS 26 Tahoe) is still a viable
third backend slot.

### Hybrid diarization tunable: `minRunSeconds = 0.0`

Lowered the gating threshold to zero so every run gets the embedding override pass regardless of duration. Previously runs under 0.3s fell through to Deepgram's IDs, which proved less reliable than even noisy short-audio embeddings. Tradeoff is more variance on tiny utterances ("art", "yeah") but no more silent fallback to Deepgram on short runs.

### Goal State: Advanced Transcription
Captured vision for speaker diarization, voice profiles, multi-model offerings, and optional remote GPU inference (Pi Pods). See: `02-active/future-vision-advanced-transcription.md`.

### Other Backlog

- [ ] Auto-clear speaker rename map on new transcription session (Mom's foot-gun risk: yesterday's Mom can become today's Callie if reused)
- [x] Confirm local Parakeet backend works under FluidAudio 0.14.7 (2026-05-29: builds clean, 160ms EOU stream + TDT-v3 dual-pass; live dictation confirmation still pending)
- [x] Address backspacing UX (2026-05-24: Mac typing updates are append-only; no delete/backspace events)
- [ ] Retroactive rename rewriting of already-typed transcript (open question — worth it?)
- [ ] Ensemble diarization (Deepgram + local segmentation + local identity) for harder real-world conditions
- [ ] Test iPhone Local mode on device end-to-end
- [ ] Enable / test iOS type-anywhere keyboard flow
- [ ] Hot-swap backends without restart
- [ ] App notarization

## Quick Commands

```bash
# Mac - build & run
cd ~/Workspace/yappatron
./scripts/run-dev.sh

# Tail diarization diagnostics during a session
tail -F ~/Library/Application\ Support/Yappatron/hybrid-diag.log

# VPS - deploy website
cd ~/code/yappatron/packages/website
npm run build
CLOUDFLARE_API_TOKEN=$(cat ~/.config/cloudflare/pages-token) npx wrangler pages deploy dist --project-name yappatron
```
