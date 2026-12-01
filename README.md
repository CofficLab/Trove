# Trove

Trove is a native macOS manager for Alibaba Cloud OSS (Object Storage Service). It manages connections, browses buckets and objects, uploads / downloads / deletes files, copies presigned URLs, and exposes read-only OSS tools to the built-in agent.

Trove is a sibling of [Lode](https://github.com/CofficLab/Lode) and Wharf and keeps the Lumi Kernel / Provider / Plugin architecture: the kernel owns lifecycle and dependency assembly, Providers supply host capabilities, Plugins implement storage features.

📖 [中文版](README_zh.md) | [English](README.md)

[![Swift](https://img.shields.io/badge/Swift-6.0+-orange.svg)](https://swift.org)
[![macOS](https://img.shields.io/badge/macOS-14.0+-blue.svg)](https://developer.apple.com/macos/)
[![License](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

## Features

- **Connection management** — save, edit and switch OSS connections; AccessKey secrets live in the macOS Keychain, the data folder only keeps endpoint and key ID.
- **Bucket browser** — list buckets for the active connection.
- **Object browser** — folder-style navigation, search, pagination.
- **File actions** — upload, download, delete (with recursive folder delete), copy presigned URL.
- **Agent tools** — read-only tools (`oss_list_buckets`, `oss_list_objects`, `oss_object_info`, `oss_presigned_url`) bound to the connection selected in the UI.

v0.1 signs requests with OSS signing V1 (HMAC-SHA1) over HTTPS only.

## Structure

| Path | Description |
|------|-------------|
| `TroveApp/` | SwiftUI entry point and host manifest: the composition root interpreted by shared LumiFactory |
| `Packages/PluginAliyunOSS/` | OSS plugin: client, signer, XML parsing, workspace UI, settings page, Agent tools |
| `project.yml` | XcodeGen definition (the `.xcodeproj` is generated, not committed as the source of truth) |

Shared capabilities (LumiFactory, LumiKernel, LumiProviders, LumiUI, ...) are pulled as remote Swift Packages and are not copied into this repository. `TroveApp/TroveHostManifest.swift` declares only host differences: brand identity, plugin list, storage / theme configuration, app-domain providers and wiring.

## Build

Requirements:

- macOS 14 or later
- Xcode 27.0 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```sh
xcodegen generate
xcodebuild -project Trove.xcodeproj -scheme Trove -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

Single-architecture builds only: `generic/platform=macOS` compiles both arm64 and x86_64 and hits the single-arch validation of embedded executables.

## Test

```sh
swift test --package-path Packages/PluginAliyunOSS
```

The suite covers signer canonicalization, key encoding, XML parsing and connection profile persistence.

## License

GPLv3. See [LICENSE](LICENSE).
