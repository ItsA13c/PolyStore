<p align="center"><img src="baristore/logo.png" width="112" alt="PolyStore"></p>

<h1 align="center">PolyStore</h1>

<p align="center"><b>Minimal OLED-black multi-Apple-ID app store for iPhone and iPad.</b><br>
Native SwiftUI + Objective-C iOS app (`PolyStore/`) and legacy a-Shell Python edition (`baristore/`).</p>

<p align="center">Based on <a href="https://github.com/barismd/BariStore">BariStore</a> (MIT Licence).</p>

## Native Swift / Objective-C App (`PolyStore/`)

Built with **Swift 5.9, SwiftUI (iOS 17+), CryptoKit, Security.framework, and Objective-C** (`zlib` ZIP/IPA archive + Mach-O `CodeDirectory v0x20400` signer + ASN.1 DER coder + network/loopback VPN inspection).

### Architecture

- **`Sources/PolyObjC/`** (Objective-C):
  - `PSDeviceInfo` — device metadata, Wi-Fi IPv4 discovery, `utun*` & UDP `10.7.0.1` loopback VPN probe
  - `PSMachOSigner` — thin/fat Mach-O slice inspector, `brk` JIT profile detector, `CodeDirectory v0x20400` (SHA-256, 16 KiB pages), designated requirements, `SuperBlob`, `LC_CODE_SIGNATURE` embedder
  - `PSZipArchive` — `zlib`-backed `.ipa` reader/writer preserving POSIX permissions with path-traversal protection
  - `PSDERCoder` — ASN.1 DER encoder/decoder and Apple DER entitlements serializer
- **`Sources/PolyCore/`** (Pure Swift, testable via `swift test`):
  - `Models` — `AppleAccount`, `AccountQuota`, `PoolSummary`, `InstalledApp`, `EnterpriseCert`, `CatalogSource`, `CatalogApp`, `PairingRecord`, `PolySettings`
  - `AccountPool` — deterministic `pickBest` failover, unified quota aggregation, isolated multi-account `refreshAllIsolated`
  - `Protocols` — `TLV8`, `SipHash-2-4`, `OPACK`, `CryptoKit` HKDF/ChaCha20-Poly1305, `RemoteXPC` frame header
  - `AppleServices` — Anisette v3 client, GrandSlam constants (`-29004` identity retry handling), Developer Portal `QH65B2` XML plist API
  - `Storage` — atomic `0600` JSON storage, iOS `KeychainStore`, `LogRedactor`, non-destructive zero-resign `BariStoreImporter`
  - `CatalogStore`, `Pairing`, `Certificates`, `AppSigner`
- **`Sources/PolyStoreApp/`** (Minimal OLED-black SwiftUI):
  - Pure `#000000` canvas, `#09090B` `0.5pt` hairline cards, electric mint-teal `#5EEAD4` accent, zero blur
  - Floating capsule tab bar (iPhone) / sidebar (iPad)
  - Featured carousel, category shelves, Search, News, App Detail with Advanced options & Pool picker, My Apps with expiry rings & isolated Refresh All, Apple ID Pool dashboard, Sources, Pairing, Certificates, Import from BariStore, Storage, sanitized Log, About

### Build & Test (macOS / Xcode 15+)

```sh
cd PolyStore
swift test
brew install xcodegen
xcodegen generate
open PolyStore.xcodeproj
```

GitHub Actions (`.github/workflows/ios-build.yml`) runs `swift test`, generates `PolyStore.xcodeproj`, compiles an unsigned Release build on `macos-latest`, and uploads `PolyStore-unsigned.ipa` as a workflow artifact.

## Legacy a-Shell Edition (`baristore/`)

```sh
curl -fsSL https://raw.githubusercontent.com/ItsA13c/PolyStore/main/docs/install.sh | sh
```

Then type `polystore` (or `baristore`).

## License & Attribution

MIT License ([LICENSE](LICENSE)).

PolyStore is based on [BariStore](https://github.com/barismd/BariStore) (`Copyright (c) 2026 BariStore contributors`). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Not affiliated with Apple or `barismd`.
