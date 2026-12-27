<p align="center"><img src="baristore/logo.png" width="112" alt="PolyStore"></p>

<h1 align="center">PolyStore</h1>

<p align="center"><b>OLED-black multi-Apple-ID app store for iPhone and iPad.</b><br>
Pool free Apple IDs with automatic App ID failover, isolated refresh, and zero computer required.</p>

<p align="center">Based on <a href="https://github.com/barismd/BariStore">BariStore</a> (MIT Licence).</p>

## What PolyStore adds

- **Pure OLED black UI:** `#000000` background, `#09090B` crisp hairline cards (no blur/shadow overhead for WebKit), and teal-cyan accents (`#5EEAD4` / `#0D9488`) enabled by default.
- **Automatic multi-Apple-ID pooling:** Tracks cached App ID quotas per signed-in Apple ID and automatically routes new installs to a healthy account with free slots (`Auto-select account`), while keeping existing Team IDs intact on updates/replacements.
- **Unified quota dashboard:** Options › Apple ID shows total free App IDs across all pooled accounts, reset date, app counts, and per-account progress bars and health badges (`Default`, `Paid`, `Needs sign-in`, `X/10 free`).
- **Isolated multi-account refresh:** If one Apple ID's session expires during Refresh All, PolyStore marks it `Needs sign-in` and continues refreshing every healthy account instead of aborting the batch.
- **One-tap per-account re-auth:** Sign back into any specific pooled account directly from its row menu.
- **Zero-resign BariStore compatibility:** Reads `~/Documents/.baristore` directly by default so existing BariStore apps, sessions, anisette identities, certificates, pairing files, sources, and stored IPAs carry over with **no re-signing**. If you run PolyStore separately via `POLYSTORE_HOME`, use **Options › Storage › Import from BariStore** for a non-destructive copy.

## Install

In [a-Shell](https://apps.apple.com/app/id1473805438) or [a-Shell mini](https://apps.apple.com/app/id1543537943) on iOS 17.4+:

```sh
curl -fsSL https://raw.githubusercontent.com/ItsA13c/PolyStore/main/docs/install.sh | sh
```

Then type `polystore` (or `baristore`).

### Commands

| Command | Description |
|---|---|
| `polystore` / `baristore` | Opens PolyStore. |
| `polystore refresh` | Refreshes all installed apps (isolated per account). |
| `polystore expiry` | Prints expiration status (`--json` supported). |
| `polystore openjit APP` | Launches an app with JIT enabled. |
| `polystore openjit lc APP` | Launches a LiveContainer app with JIT enabled. |
| `polystore update` | Updates PolyStore from `ItsA13c/PolyStore`. |
| `polystore log` | Prints the sanitized log. |

## Important notes

- **Upstream caveats still apply:** Apple enforces 10 App IDs per free Apple ID per rolling 7 days, periodically expires cached sessions (requiring 2FA), and may reject new anisette identities (`-29004`) or lock accounts (`-20209`).
- **Untested on physical iOS devices:** Verified with unit/web tests and headless Chromium rendering on Linux.

## License & Attribution

MIT License ([LICENSE](LICENSE)).

PolyStore is a derivative work based on [BariStore](https://github.com/barismd/BariStore) (`Copyright (c) 2026 BariStore contributors`). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Not affiliated with Apple or `barismd`.
