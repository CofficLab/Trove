# Trove security model

This document records Trove's deliberate application-sandbox decision and the
hardening that stands in for it. It is a decision record, not a tutorial.

## Decision: App Sandbox is intentionally disabled

`Trove.xcodeproj` sets `ENABLE_APP_SANDBOX: NO`, matching Lode and Wharf.
Enabling the sandbox would break shipped functionality that cannot be expressed
with sandbox entitlements alone:

- **Legacy storage migration.** At launch the kernel migrates plugin data from
  pre-rename directories under `~/Library/Application Support`
  (`HostStorageConfiguration.legacyDirectoryMigrations`). A sandboxed process
  cannot read those locations.
- **Local web API.** `ProviderWebServer` hosts a localhost HTTP API for
  automation. Under the sandbox it needs `com.apple.security.network.server`
  and still conflicts with the migration constraints above.
- **Sparkle updates.** The updater replaces the app bundle on disk; the
  non-sandboxed Hardened Runtime configuration is the supported Sparkle setup.

## Alternative hardening in place

- **Hardened Runtime** is enabled (`ENABLE_HARDENED_RUNTIME: YES`). This enforces
  code-signing integrity, restricts dylib hijacking and `DYLD_*` injection, and
  is a prerequisite for notarization.
- **User-selected file access.** Upload and download go through open/save
  panels; `com.apple.security.files.user-selected.read-write` is declared in
  `TroveApp/App.entitlements` for future sandbox-readiness.
- **Credential storage.** OSS AccessKey secrets and LLM API keys live in the
  macOS Keychain; plugin data folders keep only non-secret metadata (endpoint,
  AccessKey ID, profile names).
- **HTTPS-only OSS requests.** The OSS client refuses non-HTTPS endpoints.
- **Read-only agent tools.** The bundled agent exposes read-only OSS tools
  (list buckets / objects, object info, presigned URL); destructive actions stay
  in the UI behind explicit confirmation.
- **Notarization-ready signing.** Release builds are signed with a Developer ID
  certificate, a secure timestamp, and submitted for notarization by
  `.github/workflows/release.yml`.

## What enabling the sandbox later would require

1. Add `com.apple.security.network.client` and
   `com.apple.security.network.server` (OSS requests, local web API).
2. Rework or drop the Application Support migration step and move plugin data
   under the app container from day one.
3. Revisit Sparkle's installer under sandbox constraints.
4. Add `keychain-access-groups` if migrating to the data-protection keychain.

Until those trade-offs are acceptable, the non-sandboxed Hardened Runtime build
is the supported configuration.
