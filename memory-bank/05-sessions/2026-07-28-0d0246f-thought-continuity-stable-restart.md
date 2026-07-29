# 2026-07-28 — Thought continuity and stable restart

## Commit

- `0d0246f` — Keep live transcription thoughts together
- `9d52813` — Verify the installed app launch path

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
- Changed local app builds to select a stable Keychain code-signing identity
  when available, with an explicit warning and ad-hoc fallback when it is not.
- Added Accessibility-permission observation so the first approval triggers
  an automatic app relaunch.
- Reworked the local installer to build before stopping the active app, retain
  a recoverable backup, verify the installed signature, health-check the
  relaunched process, and restore the previous app on failure or interruption.
- Changed installer launch/rollback calls to open the exact bundle path instead
  of using application-name resolution, and made the health check require that
  the one running process came from `/Applications/Yappatron.app`.

## Verification

- `git diff --check`
- `bash -n scripts/build-app.sh`
- `bash -n scripts/run-dev.sh`
- `./scripts/build-app.sh`
- Repeated the release build and confirmed the designated requirement matched
  across rebuilds.
- Confirmed the release bundle satisfies its designated requirement and has:
  - identifier `com.yappatron.app`;
  - Apple Development authority;
  - team identifier `Z3RF5257M2`;
  - the expected microphone and Apple Events usage descriptions.
- Confirmed the built binary contains `OpenAI Live Transcribe`,
  `Press Enter After Thought`, and `Send Complete Thoughts to Webhook`.
- Confirmed the previously installed ad-hoc app used a changing
  `cdhash`-based designated requirement with no team identifier, which was the
  source of repeated macOS permission identity churn.
- The first merged install exposed that the prior process-count-only check
  could report success without proving which registered copy Launch Services
  opened. The follow-up commit adds the executable-path assertion before an
  install can be considered healthy.

The release build retains pre-existing warnings about three unhandled resource
files and a non-Sendable `TranscriptionEngine` capture. No new build warnings
were introduced.

## Deployment status

- The stable-signed release bundle is built and verified.
- Pull-request merge, installation to `/Applications/Yappatron.app`, restart,
  and installed-process verification are pending.
- Because this replaces the old ad-hoc identity, macOS may require one final
  microphone and Accessibility approval during migration. Subsequent builds
  signed with the same identity should preserve those approvals.

## Manual QA gaps

- Dictate a multi-sentence thought with a normal sentence pause and confirm
  Enter is pressed only after the longer thought boundary.
- Verify push-to-talk submits once on release even if OpenAI finalized multiple
  internal segments while the key was held.
- Verify the one-time stable-signing migration approval and automatic
  Accessibility relaunch in System Settings.
- Perform one later stable-signed reinstall and confirm neither permission is
  requested again.

## Source

- [OpenAI Realtime transcription guide](https://developers.openai.com/api/docs/guides/realtime-transcription)
