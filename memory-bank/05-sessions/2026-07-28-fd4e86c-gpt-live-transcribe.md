# 2026-07-28 — GPT Live Transcribe migration

## Commit

- `fd4e86c` — Use GPT Live Transcribe for realtime STT

## What changed

- Replaced `gpt-realtime-whisper` with OpenAI's recommended
  `gpt-live-transcribe` model in the macOS Realtime transcription provider.
- Replaced the old singular `language` hint with the new model's required
  `languages: ["en"]` configuration.
- Set transcription delay to `minimal` for Yappatron's latency-sensitive live
  typing workflow.
- Updated the README, feature reference, website copy, and active memory-bank
  state.
- Documented the current $0.017/minute ($1.02/hour) audio-duration price. This
  is the same price as `gpt-realtime-whisper`; the migration is not a cost
  reduction.

## Verification

- OpenAI Realtime WebSocket configuration smoke test:
  `session.created` followed by `session.updated` for
  `gpt-live-transcribe`, `languages: ["en"]`, and `delay: "low"`.
- Streamed the existing 11.2-second `deepgram-cutoff-bait.aiff` fixture through
  the old and new models.
  - `gpt-realtime-whisper`, `low`: 812 ms to first delta, 2.56% normalized WER.
  - `gpt-live-transcribe`, `minimal`: 403 ms to first delta, 0% normalized WER,
    with the final transcript 640 ms after audio ended.
- Repeated the live API configuration and full fixture transcription with the
  exact final `minimal` configuration.
- `swift build`
- `swift build -c release`
- `./scripts/build-app.sh`
- `npm run build` in `packages/website`
- `git diff --check`
- Website `content.json` parsed successfully.

The Swift builds retain pre-existing warnings about three unhandled resource
files and a non-Sendable `TranscriptionEngine` capture. No new build warnings
were introduced.

## Deployment status

- Built and ad-hoc signed `build/Yappatron.app`.
- No app installation, website deployment, or release was performed; this work
  is prepared for pull-request review.

## Manual QA gaps

- The A/B result is one fixture, not a representative accuracy benchmark.
- The built app has not been exercised with live microphone dictation or long
  pauses in the full UI.
- Keyword hints and broader language hints supported by `gpt-live-transcribe`
  remain available follow-up work.

## Sources

- [OpenAI Realtime transcription guide](https://developers.openai.com/api/docs/guides/realtime-transcription)
- [GPT Live Transcribe model](https://developers.openai.com/api/docs/models/gpt-live-transcribe)
- [OpenAI API pricing](https://developers.openai.com/api/docs/pricing)
