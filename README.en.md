# MemoNode

[Русский](README.md) | **English**

**MemoNode** is a local-first infinite canvas app for notes, ideas, and visual mind maps on **Windows** and **Android**. All data stays locally on your device — no cloud, no accounts, no subscriptions. Boards can be exported and shared as self-contained `.mnode` archives (graph + attachments).

## Key Features

- **Infinite Canvas & Material Design 3** — free-form node layout, smooth Bezier or orthogonal routed connections, minimap, search, auto-layout, attachments (images, files, links), and an optional **OLED / Nothing** preset (monochrome or signal red).
- **Direct Encrypted LAN Sync (PC ↔ Phone)** — pair via QR code or 6-digit code with end-to-end encryption (`X25519` + `HKDF-SHA256` + `ChaCha20-Poly1305`) and SAS/fingerprint verification.
- **Offline Outbox & Data Safety** — mobile edits queue in a local `outbox`, conflicts are resolved safely (`keep_both` by default), and automatic rolling backups are created before risky operations.
- **Local MCP Bridge (`mcp_server/`)** — connect local AI clients to your boards on Windows strictly over `127.0.0.1` with a Bearer token (plus offline `.mnode` reading).

## Download

Prebuilt binaries for Windows and Android are available on **[GitHub Releases](https://github.com/CWimZy0/MemoNode/releases/latest)**.

- **Windows (x64):** extract `MemoNode-v0.1.0-windows-x64.zip` and run `MemoNode.exe`.
- **Android:** install `MemoNode-v0.1.0-android-arm64-v8a.apk` (recommended for most modern phones) or `armeabi-v7a` for older 32-bit devices.

> **Notes before running:**
> - Releases are not signed with a paid developer certificate, so **Windows SmartScreen** and **Google Play Protect** may show a standard unknown-publisher warning.
> - For PC ↔ phone LAN sync, allow incoming connections for `MemoNode.exe` in Windows Firewall under the **Private network** profile (TCP `47822` and UDP `47823`).

## Build from Source

Requires Flutter SDK (Dart `>= 3.14`), Visual Studio C++ toolchain (for Windows), and Android SDK (for Android).

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test

# Windows (Release)
flutter build windows --release

# Android (split-per-abi Release APKs)
flutter build apk --release --split-per-abi
```

## Local MCP Server

The [`mcp_server/`](mcp_server/README.en.md) directory contains a zero-dependency Python 3 `stdio` MCP server. When MemoNode runs on Windows, it automatically starts the local bridge on `127.0.0.1:47821` and writes `mcp_bridge.json`.

Quick check:

```powershell
python "mcp_server/server.py" --self-check
```

See [mcp_server/README.en.md](mcp_server/README.en.md) for client configuration and the full tool list.

## License

Distributed under the MemoNode Non-Commercial License ([LICENSE](LICENSE)): you are free to use, copy, modify, and rewrite the software, **except** that selling or commercializing the software or derivative works is prohibited.
