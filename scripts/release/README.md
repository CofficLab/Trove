# Release pipeline

Trove ships outside the Mac App Store as a notarized, Hardened Runtime build
with Sparkle auto-update. This directory contains the release tooling; no
credentials or signing keys live in the repository.

## One-time setup

1. **EdDSA update-signing key.** Trove has its own key pair; only one is ever
   needed for the project:

   ```sh
   scripts/release/generate-key.sh          # ~/.config/trove/sparkle-ed-private.key
   ```

   The script stores the private key in the login keychain (account
   `ed25519-trove`), exports it to a 600-permission file outside the repository,
   and prints the matching public key. The public key is committed in
   `TroveApp/Trove-Info.plist` (`SUPublicEDKey`); the private key goes into the
   repository secret `SPARKLE_PRIVATE_KEY_TROVE` (whole file, one line).

   Rotating the key invalidates every installed copy's ability to accept
   updates, so rotate only before the first public release.

2. **Notarization credentials.** The CI workflow consumes the same
   organization-level secrets as Lode and Wharf
   (`BUILD_CERTIFICATE_BASE64`, `BUILD_CERTIFICATE_P12_PASSWORD`,
   `APP_STORE_CONNECT_KEY_*`, `COFFIC_APP_UPLOAD_KEY`). Without the
   certificate, the workflow still releases, but the DMG is ad-hoc signed and
   macOS quarantines it on download.

3. **Sparkle tools.** `generate-key.sh` / `make-appcast.sh` / `release.sh`
   download the official Sparkle distribution into
   `~/.cache/trove-sparkle/<version>` automatically, or use `SPARKLE_BIN_DIR`
   to point at an existing `bin/` directory.

## Cutting a release

The supported path is GitHub Actions, mirroring Lode: every push to `main`
publishes a release, bumping the patch version when the project version is not
ahead of the latest tag.

`.github/workflows/release.yml` builds Release (arm64), packages the designed
DMG, signs and notarizes it when the Developer ID secrets exist, feeds it
through `make-appcast.sh`, publishes `Trove-<version>.dmg` plus `appcast.xml`
as release assets, and mirrors both to the data service.

- Feed URL: `SUFeedURL` in `TroveApp/Trove-Info.plist` points at
  `https://github.com/CofficLab/Trove/releases/latest/download/appcast.xml`.
- Enclosures point at `releases/download/<tag>/Trove-<version>.dmg`, i.e. the
  release that owns the DMG.

A fully local run is possible with:

```sh
export TROVE_SPARKLE_ED_KEY_FILE=~/.config/trove/sparkle-ed-private.key
export TROVE_NOTARY_PROFILE=TROVE_NOTARY_PROFILE
export TROVE_DOWNLOAD_URL_PREFIX=https://github.com/CofficLab/Trove/releases/download/v1.0.0/
scripts/release/release.sh 1.0.0 2
```

## Security notes

- Updates are accepted only with a valid EdDSA signature matching
  `SUPublicEDKey`; the feed must be HTTPS in production.
- The private signing key and notarization credentials never enter the
  repository or CI logs.
- See `docs/security-model.md` for the sandbox / Hardened Runtime decision.
