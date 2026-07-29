# 2026-07-28 — Live Transcribe model label

## Commit

- `3755b10` — Label the live transcription model clearly

## What changed

- Changed the OpenAI backend's user-facing name from `OpenAI Realtime` to
  `OpenAI Live Transcribe`.
- Kept the enum raw value `OpenAI Realtime` unchanged so the existing
  `sttBackend` selection and `apiKey_OpenAI Realtime` preference remain valid.
- Updated the backend menu, current-backend status, settings/about copy,
  API-key prompt, restart warning, README, feature reference, website copy, and
  active memory.
- Kept technical Realtime API references and errors named `OpenAI Realtime`
  where they describe the transport rather than the selected transcription
  model.

## Verification

- `git diff --check`
- `./scripts/build-app.sh`
- `npm run build` in `packages/website`
- Confirmed the signed app binary contains:
  - `OpenAI Live Transcribe` as the display label;
  - `OpenAI Realtime` as the persisted raw value/API name;
  - `gpt-live-transcribe` as the model.
- Confirmed the existing `sttBackend` preference remains `OpenAI Realtime`.

The app build retains pre-existing warnings about three unhandled resource
files and a non-Sendable `TranscriptionEngine` capture. No new warnings were
introduced.

## Deployment status

- The updated app bundle was built and ad-hoc signed.
- Installation and restart were pending when this commit was recorded.

## Manual QA gaps

- Verify the menu bar's backend summary and backend submenu visually show
  `OpenAI Live Transcribe` after installation.
- Verify live dictation still starts without asking for the already-stored API
  key.
