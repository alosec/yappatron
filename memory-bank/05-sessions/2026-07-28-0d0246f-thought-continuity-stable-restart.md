# 2026-07-28 — Thought continuity and reliable restart

## Commit

- `0d0246f` — Keep live transcription thoughts together
- `9d52813` — Verify the installed app launch path
- `4498ba4` — Recover safely from rejected local signing

## What changed

- Kept OpenAI Live Transcribe's low-latency manual audio commits, but stopped
  treating every provider-final transcript segment as a complete user thought.
- In always-on mode, finalized OpenAI segments now accumulate for an additional
  1.5-second grace period. New speech cancels that pending submission, so
  adjacent sentences remain in the same typed message or webhook payload.
- In push-to-talk mode, finalized segments accumulate until the hotkey is
  released.
- Changed the menu and settings wording from final utterances/speech to
  complete thoughts so the UI describes the new behavior.
- Changed local app builds to try a Keychain code-signing identity, assess the
  signed bundle with Gatekeeper, and refuse to launch a rejected certificate.
- Restored the previously working standard local ad-hoc signature when the
  only Keychain identity proved revoked. The fallback deliberately keeps its
  normal changing `cdhash`; a non-revoked certificate remains necessary for
  certificate-backed permission persistence.
- Added Accessibility-permission observation so the first approval triggers
  an automatic app relaunch.
- Reworked the local installer to build before stopping the active app, retain
  a recoverable backup, verify the installed signature, health-check the
  relaunched process, and restore the previous app on failure or interruption.
- Added host-architecture validation and explicit Launch Services registration.
- Local ad-hoc builds now launch as a user `launchctl` job, avoiding the stale
  Launch Services execution block while still requiring that the healthy
  process came from `/Applications/Yappatron.app`.
- App-initiated restarts use the same `launchctl` path, including the automatic
  restart after Accessibility becomes active.

## Verification

- `git diff --check`
- `bash -n scripts/build-app.sh`
- `bash -n scripts/run-dev.sh`
- `./scripts/build-app.sh`
- Confirmed the candidate Apple Development signature was structurally valid,
  but Gatekeeper rejected it with `CSSMERR_TP_CERT_REVOKED`; the build now
  catches that state before installation or launch.
- Confirmed the fallback release bundle satisfies its ad-hoc designated
  requirement, has identifier `com.yappatron.app`, supports the host's `arm64`
  architecture, and has the expected microphone and Apple Events usage
  descriptions.
- Confirmed the built binary contains `OpenAI Live Transcribe`,
  `Press Enter After Thought`, and `Send Complete Thoughts to Webhook`.
- Confirmed the standard ad-hoc fallback uses a changing `cdhash`-based
  designated requirement with no team identifier. It restores safe local
  launch behavior but may require Accessibility approval after binary changes.
- The first merged install exposed that the prior process-count-only check
  could report success without proving which registered copy Launch Services
  opened. The follow-up commit adds the executable-path assertion before an
  install can be considered healthy.
- Installed the fallback-signed release and confirmed it remained healthy
  after startup under `launchctl`, automatically relaunched after Accessibility
  became active, and ran from the exact expected executable path.
- Confirmed the installed executable matched the release build, the saved
  backend remained `OpenAI Realtime`/OpenAI Live Transcribe, and the stored API
  key remained present without printing it.

The release build retains pre-existing warnings about three unhandled resource
files and a non-Sendable `TranscriptionEngine` capture. No new build warnings
were introduced.

## Deployment status

- Thought continuity shipped through PR #8; exact-path installer verification
  shipped through PR #9.
- Commit `4498ba4` is installed at `/Applications/Yappatron.app` and running
  under the `com.yappatron.app.local` user launch job.
- The stored OpenAI Live Transcribe configuration is intact.
- The rejected-signature recovery pull request is pending.

## Manual QA gaps

- Dictate a multi-sentence thought with a normal sentence pause and confirm
  Enter is pressed only after the longer thought boundary.
- Verify push-to-talk submits once on release even if OpenAI finalized multiple
  internal segments while the key was held.
- Renew or replace the revoked Apple Development certificate before claiming
  certificate-backed permission persistence across future binary rebuilds.

## Source

- [OpenAI Realtime transcription guide](https://developers.openai.com/api/docs/guides/realtime-transcription)
