# Security review: release pipeline (2026-11-28)

| | |
|---|---|
| **Change** | `release-please.yml` dispatches the client build on its `lectale-v*` tag; `release.yml` builds, signs, verifies, attests and publishes (`spec/tasks/m2b-release-workflow.md`, ADR-0013, threat model row 7.3) |
| **Built by** | Codex |
| **Reviewer** | Claude `security-reviewer` |
| **Verdict** | Fix first |

## Findings

| # | Severity | Finding | Fix |
|---|---|---|---|
| 1 | High | A forged tag reaches the signing keys. Anyone or anything that can push a tag, including a write-capable token or an agent misled by course content, can push `lectale-v9.9.9` at any commit, create a matching draft and dispatch the workflow. The environment's tag policy passes, and the keys sign attacker-chosen binaries (`release.yml:99`, `release-please.yml:8-13,66`). | Owner settings: a required reviewer (the owner) on the `release` environment, and a tag ruleset that blocks creating, updating and deleting `refs/tags/lectale-v*` except by release-please. Add both to the runbook, step 4. |
| 2 | Medium | Signing runs before the release is validated, so a bogus `release_id` still yields a signed artifact (`release.yml:94-166` vs `:204-209`). | A preflight job checks the ID, tag, SHA and draft state; the signing job `needs` it. |
| 3 | Medium | Assets upload by tag, but the release publishes by ID. With two drafts on one tag, the wrong draft may get the assets, and the verified release goes public empty or with planted files (`release.yml:210-211`). | Upload to `releases/$RELEASE_ID/assets`. Before publishing, list that release's assets and compare names and digests with the verified set. |
| 4 | Medium | The signature doesn't bind the release, so an older signed `SHA256SUMS`, its `.sig` and its assets can be replayed under a newer tag. The client would then offer an old, vulnerable build (`sign-and-verify.sh:409-418`). | Sign `"<tag>\n"` followed by the `SHA256SUMS` bytes; the client requires the tag to match. |
| 5 | Medium | Untested checks: bad names (`../x`, `-x`, `.x`), a non-Ed25519 key, a missing `.sig`, an extra file. `expect_failure` accepts any failure, including the wrong reason (`sign-and-verify.sh:372-378,401-405`, `test.sh:452-458`). | Add these cases and assert the failure reason. |
| 6 | Low | Verification derives the public key from the secret, so it proves only self-consistency (`release.yml:145,153`). | Verify against a committed public key file; later, also run the client verifier, as ADR-0013 asks. |
| 7 | Low | The Gradle wrapper has no `distributionSha256Sum`, and the `windows-latest` and `macos-latest` runners float. | Pin the wrapper checksum and the runner images. |

## Checked and clean

- Secrets go through env, never argv. Files get mode 600, are unset after use, and are removed in an `always()` step. Nothing is echoed. The deploy key is deleted before the build.
- No `${{ }}` inside `run:` blocks.
- `release_id` must be numeric, and the release's tag, SHA, draft and non-prerelease fields are checked, so `edge-api` releases and `releases/latest` are never used.
- `id-token: write` is granted only on the attest job. `actions: write` is needed because tags pushed with `GITHUB_TOKEN` don't start workflows, and it sits on a job that runs only `gh`.
- Actions are pinned by SHA, and caching is off.
- The verify script: Ed25519 signing uses `-rawin`; a strict name charset; `cmp` against a recomputed manifest; `set -eu` with a cleanup trap.

## Round 2 (same day)

Claude's security-reviewer re-checked commit 1c5c88e. Findings 2 to 7 are closed in code.
- Finding 7's two unconfirmed values were checked by the orchestrator. The Gradle `distributionSha256Sum` matches gradle.org's published checksum, and `macos-26` is a listed GitHub-hosted runner label.
- `uses: $/...` is GitHub's documented and recommended form for a reusable workflow in the same repository (docs.github.com, "Reuse workflows", fetched 2026-11-28).

Finding 1 stays open until the owner sets the required reviewer on the `release` environment, with administrator bypass off. That setting alone stops a forged tag from reaching the keys. The tag ruleset is optional hardening, because it needs a dedicated GitHub App to issue release-please's token.

Follow-ups:
- The client verifier must build the same signed message: the tag, one LF byte, then the `SHA256SUMS` bytes. It must require the tag to equal the release it offers. This goes into the update-notice task spec.
- Low, residual: an asset could be added between the final listing and the publish call. The required reviewer limits who can do that.
- Small gap: no test yet for a malformed tag string.
