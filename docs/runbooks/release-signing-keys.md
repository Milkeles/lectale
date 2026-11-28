# Runbook: create the release signing keys

Two keys protect every update Lectale ships (ADR-0013). The owner creates them on their own computer, so no agent session ever holds them. The commands were tested on 2026-11-21 with OpenSSL 3.0 and the JDK's `keytool`, using throwaway keys.

| Key | Protects | If it is lost | If it leaks |
|---|---|---|---|
| Update signing key (Ed25519) | The signed `SHA256SUMS` on each release; the app refuses downloads that don't match it | New releases can't be verified until an app update ships a new public key | Anyone could sign a fake release: make a new key, ship its public key in an update, and delete the old secret |
| Android release key | The APK signature; Android only installs an update signed with the same key | Existing installs can't update in place; users must uninstall first | Anyone could publish an APK Android accepts as an update |

## When to do this

Once, before the first release that the update notice should see. Keep both private files and the password in your password manager. They can't be recovered from GitHub.

## Steps

1. In a terminal, make an empty folder and go into it. On Windows, use Git Bash, which includes OpenSSL.

2. Create the update signing key and print its public half:

   ```bash
   openssl genpkey -algorithm ed25519 -out lectale-update-key.pem
   openssl pkey -in lectale-update-key.pem -pubout -outform DER | tail -c 32 | base64
   ```

   The second command prints one line ending in `=`. Replace the placeholder line in `tool/release/update-key.pub.b64` with that public key. Use the same key in the app's update verifier.

3. Create the Android release key. `keytool` comes with Java; Android Studio bundles one (on Linux, `~/android-studio/jbr/bin/keytool`). Choose a long password when asked:

   ```bash
   keytool -genkeypair -keystore lectale-release.p12 -storetype PKCS12 \
     -keyalg RSA -keysize 4096 -validity 10000 -alias lectale -dname "CN=Lectale"
   base64 -w0 lectale-release.p12 > lectale-release.p12.b64
   ```

   On macOS, use `base64 -i lectale-release.p12 -o lectale-release.p12.b64` for the second line.

4. In GitHub, go to `Milkeles/lectale` → **Settings → Environments → New environment** and name it `release`. Under **Deployment branches and tags**, choose **Selected branches and tags** and add the tag pattern `lectale-v*`, so only release tags can use these secrets. Under **Deployment protection rules → Required reviewers**, add your owner account as the sole reviewer and save the protection rules. Disable administrator bypass so the signing job always waits for review. Add these environment secrets:

   | Secret | Value |
   |---|---|
   | `UPDATE_SIGNING_KEY` | the whole contents of `lectale-update-key.pem`, including the BEGIN and END lines |
   | `ANDROID_KEYSTORE_BASE64` | the contents of `lectale-release.p12.b64` |
   | `ANDROID_KEYSTORE_PASSWORD` | the password from step 3 |

   The required reviewer is the control that matters: with it, no tag can reach
   the signing keys without your approval in the Actions tab, so don't publish a
   release until it is set.

   **Optional, later hardening (needs a new GitHub App):**
   In **Settings → Rules → Rulesets → New ruleset → New tag ruleset**,
   set enforcement to **Active**. Under **Target tags**, include the pattern
   `lectale-v*` (the full ref pattern is `refs/tags/lectale-v*`). Enable
   **Restrict creations**, **Restrict updates** and **Restrict deletions**.
   In **Bypass list**, allow only the owner and the dedicated GitHub App that
   issues release-please's installation token. If you select the repository
   admin role for the owner, make sure the owner is its only member. The
   ruleset grants bypass to identities. The workflow currently uses the
   repository's automatic `GITHUB_TOKEN`, so wire release-please's
   `token` input to the dedicated App's installation token before enabling
   the ruleset. Keep the dispatch job's existing token and permissions.

5. Save `lectale-update-key.pem`, `lectale-release.p12` and the password in your password manager. Then delete the folder.

## How the release job uses them

Release Please creates the client tag and a draft release, then dispatches the
build on that tag. Preflight checks that the release ID identifies a
non-prerelease draft with the expected tag and commit SHA, and that the tag
points to that commit. The signing job runs after preflight and owner approval
in the `release` environment.
It replaces the Android APK's build-time signature with the release signature and
verifies the resulting APK. The exact Ed25519 message is the UTF-8 release tag
(e.g. `lectale-v1.2.3`), followed by one LF byte (`0x0A`), followed by the
verbatim bytes of `SHA256SUMS`, including its final newline. The client uses
the tag from the release and the downloaded manifest bytes in that same order.
The job writes the raw signature as base64 in `SHA256SUMS.sig` and verifies
it against the committed public key from step 2. It also verifies all five
asset hashes. Signing files are restricted to the runner user and removed
even if signing fails.

After provenance attestation, the workflow attaches the verified assets and
checksum files to the draft by release ID. It publishes only after GitHub
reports exactly the verified asset names and SHA-256 digests. This order supports GitHub's immutable
releases. The app checks the signature using the public key from step 2 before
offering a download. If dispatch fails after the tag and draft exist, run
**Release Please** on that tag with the draft's numeric release ID.

## To replace a key

- **Update key:** do step 2 again, update the committed public key and replace the secret. Ship an app release that carries the new public key, then the next release is signed with the new key.
- **Android key:** existing installs can't take updates signed with a new key. Avoid this; if it happens, users uninstall and install again.
