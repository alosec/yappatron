# Yappatron direct Mac release

Yappatron's normal public Mac artifact should be a **Developer ID Application–signed, hardened-runtime, Apple-notarized, stapled app**. This is direct distribution outside the Mac App Store. The app does not need App Sandbox or Mac App Store review for this path.

The current development installer remains available for local iteration. It may use an ad-hoc signature when no usable identity exists; that fallback is intentionally not permitted by the distribution scripts.

## Why this removes the current friction

The installed development build is presently ad-hoc signed, so its code identity changes with the executable and Gatekeeper does not accept it. A stable TinyFat Developer ID identity plus the existing `com.yappatron.app` bundle identifier gives macOS a durable designated requirement. The first TinyFat-signed installation may require fresh Microphone, Accessibility, and Screen Recording consent because the signing team changes. Later correctly signed updates should retain the same identity instead of repeatedly looking like unrelated apps.

Notarization is separate from signing. Signing establishes TinyFat as publisher and enables hardened runtime. Notarization lets Apple scan the exact artifact. Stapling places Apple's acceptance ticket on the app so Gatekeeper can validate it even when offline.

## One-time Apple setup

These steps are blocked until TinyFat's paid Developer Program membership is active. Alex owns all credentials and legal/account actions.

1. Create a **Developer ID Application** certificate for the TinyFat organization and install its private key in Alex's login Keychain. Do not export or commit the certificate or private key.
2. Create a notarization credential supported by `notarytool` and store it only in Keychain under a dedicated profile, for example `tinyfat-yappatron-notary`. Do not put an Apple password, API private key, issuer, or token in the repository or environment files.
3. Confirm the distribution bundle identifier remains `com.yappatron.app`. Direct Developer ID distribution does not require an App Store Connect app record for this first release.

Creating certificates, storing notarization credentials, submitting to Apple, or installing a new signed app are separate consequential actions and require an explicit owner go-ahead.

## Build the frozen artifact

Start from a clean, committed source tree. The first release is intentionally Apple-silicon-only; add a separately tested x86_64 or universal build only if there is an actual Intel distribution requirement.

```bash
YAPPATRON_DEVELOPER_IDENTITY='Developer ID Application: TinyFat, Inc. (…)' \
YAPPATRON_MARKETING_VERSION=1.0.0 \
YAPPATRON_BUILD_NUMBER=2 \
YAPPATRON_ARCH=arm64 \
./scripts/build-distribution.sh
```

Use the exact certificate name as shown in Keychain. The command:

- refuses ad-hoc, Apple Development, or ambiguous first-identity signing;
- refuses dirty source and duplicate release directories;
- builds the exact SwiftPM release executable;
- assembles the existing stable bundle, icon, and privacy usage strings;
- signs with secure timestamp and hardened runtime;
- rejects `get-task-allow` and a missing runtime flag;
- records source commit/tree and artifact hashes;
- creates a pre-notarization ZIP;
- does **not** install, launch, submit, or wait on Apple.

The default cloud-STT release requires macOS 12. Enabling the optional FluidAudio build raises both the compiled and bundle-declared requirement to macOS 14 and must receive its own release gate.

Run the network-free release state-machine regression before every release-tool change:

```bash
./scripts/test-release-pipeline.sh
```

It verifies signing-input rejection, selection past a stale certificate, durable single-submission claims, interruption-safe duplicate refusal, one-shot in-progress behavior, rejected-result containment, and accepted-only stapling/finalization.

## Submit once

Submitting is an external Apple action. Run only after approval of the exact source and archive:

```bash
YAPPATRON_NOTARY_KEYCHAIN_PROFILE=tinyfat-yappatron-notary \
./scripts/submit-notarization.sh \
  build/distribution/Yappatron-1.0.0-2-macos-arm64
```

The script hash-checks the frozen archive and durably claims the attempt before contacting Apple. It then submits once, records the Apple receipt, and exits. If the response is lost, the claim blocks a blind duplicate; reconcile Apple’s notarization history instead. It deliberately does not poll or use `notarytool --wait`.

## Reconcile once later

```bash
YAPPATRON_NOTARY_KEYCHAIN_PROFILE=tinyfat-yappatron-notary \
./scripts/finish-notarization.sh \
  build/distribution/Yappatron-1.0.0-2-macos-arm64
```

If Apple reports `In Progress`, the command exits without changing the app. If Apple reports `Accepted`, it staples and validates the ticket, reruns strict signature and Gatekeeper assessment, creates the final ZIP, and records checksums. A rejected result fails closed; inspect Apple's log before deciding whether a new build or resubmission is justified.

## Acceptance before replacing the current app

Do not overwrite `/Applications/Yappatron.app` merely because notarization passed. First verify the final ZIP and receipt, preserve a rollback copy, then install and check:

1. `codesign --verify --deep --strict` passes.
2. Signature authority is Developer ID Application and the hardened-runtime flag is present.
3. `stapler validate` passes.
4. `spctl --assess --type execute` reports accepted.
5. Bundle identifier remains `com.yappatron.app` and architecture matches the Mac.
6. Exactly one installed Yappatron process launches from `/Applications/Yappatron.app`.
7. Microphone, Accessibility typing, Screen Recording/system-audio capture, hotkey, menu-bar behavior, cloud transcription, and authenticated Ghost webhook delivery pass.
8. Deepgram and OpenAI each recover after an injected disconnect and after Mac sleep/wake without showing a false listening state.
9. Webhook mode displays live partial text plus queued, retrying, sent, or failed delivery state without typing into the focused app.
10. A later build with an incremented build number installs over this one without another avoidable identity reset.

Every distributed artifact increments `CFBundleVersion`. Keep `CFBundleShortVersionString` stable across small iterations when appropriate.
