# beichenmc-proxy

**BeichenMC Proxy (`v1.0.0-alpha.1`, Pure Blood `0.0.23`)** — an independent, unofficial Minecraft edge proxy written in [Blood](https://github.com/anomalyco/blood) with a minimal OpenSSL 3 C shim. It supports Java Edition **1.20–26.4.1** (protocols `763–779`) and native Bedrock Edition **1.26.70** (RakNet and NetherNet WebRTC) in a single binary, paired with [BeichenMC (`beichenmc/beichenmc`)](https://github.com/beichenmc/beichenmc) via Velocity Modern Forwarding.

> **Disclaimer:** `beichenmc-proxy` is an independent, unofficial implementation and is not affiliated with, endorsed by, or sponsored by Mojang AB or Microsoft. Running it requires accepting the [Minecraft EULA](https://aka.ms/MinecraftEULA).

> **Pre-Alpha Toolchain & Cryptography Note:** This release targets **Blood `0.0.23`**, which is a **pre-alpha** compiler toolchain. All production TLS, DTLS 1.2, HTTPS, authentication, signature verification, key exchange, MACs, KDFs, and stream encryption route through **system OpenSSL 3 (`libssl` and `libcrypto`)** via `pkg/xb_ossl/ossl.blood` and the minimal C shim (`pkg/xb_ossl/c_shim/xb_ossl.c`, mirrored at `c_shim/xb_ossl.c`) — **not** unaudited pure-Blood cryptography. `tools/check-eula.sh` enforces this boundary by failing on unapproved crypto imports.

## Architecture

The workspace (`workspace.blood`) builds one executable (`apps/xbeichen_proxy`, binary entrypoint `xbeichen_proxy.main`) from nine workspace members:

| Package | Role | FFI |
|---|---|---|
| `apps/xbeichen_proxy` | Binary entrypoint (`xbeichen_proxy.main`); runs Java proxy and optional Bedrock bridge concurrently | via deps |
| `pkg/xb_proxy_core` | Velocity-compatible TCP poll reactor, auth, modern/legacy forwarding, HAProxy v1/v2, `bungeecord:main`, chat-signing stripping, status/MOTD/favicon, console buffer, Prometheus `/metrics` | `xb_ossl` |
| `pkg/xb_via` | Bidirectional Java protocol translator (`763–779`) using runtime `BVIA0002` mappings (`via/mappings.bin.zlib`) | none (`caps: []`) |
| `pkg/xb_proxy_addons` | Anti-bot firewall, limbo verification gate, static JSON permissions (`permissions.json`), local moderation store (`punishments.json`), command hiding (`plhide`), skin lookup (`skins.json` + HTTPS), proxy commands, and `beichen:client_meta` telemetry | `xb_ossl` |
| `pkg/xb_geyser` | Native Bedrock 1.26.70 bridge (protocols `2225`/`2259`, `BCBM` v1 mappings) translating batches, chunks, dialogs/forms, menus, recipes, and events to a Java `778`/`779` backend | `xb_ossl` |
| `pkg/xb_bedrock_proto` | Bedrock wire primitives, packet codecs (protocol families `944`, `2225`, `2259`), UI forms, and skin payloads | none (`caps: []`) |
| `pkg/xb_bedrock_raknet` | RakNet v11 UDP discovery, reliability, ordering, and fragmentation | `xb_ossl` |
| `pkg/xb_bedrock_nethernet` | NetherNet WebRTC transport: HTTP signaling (`/status`, `/v1/join`, `/signal`), SDP `a=identity:` verification/signing, ICE-lite STUN, DTLS 1.2, and SCTP/DataChannel framing | `xb_ossl` |
| `pkg/xb_ossl` | Thin Blood service (`xb_ossl.Ossl`) over the OpenSSL 3 shim (`pkg/xb_ossl/c_shim/xb_ossl.c`, mirrored at `c_shim/xb_ossl.c`) | `libssl`, `libcrypto` |

Both `xb_via` and `xb_bedrock_proto` declare zero capabilities (`caps: []`) and zero FFI.

## Quickstart (Linux)

### 1. Prerequisites

Linux requires glibc 2.27+, Clang 16+, OpenSSL 3 development headers, and `pkg-config`:

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends clang curl ca-certificates tar python3 libssl-dev pkg-config
```

### 2. Install Pinned Blood `0.0.23`

Install from the official `anomalyco/blood` `v0.0.23` release with verified SHA-256:

```bash
curl -fsSL https://github.com/anomalyco/blood/raw/v0.0.23/tools/install/install.sh -o /tmp/blood-install.sh
echo "efcfc001edd1fe2ca77705a0efbed7b780ce7efc7516ed6d64ec13699e1c6fc3  /tmp/blood-install.sh" | sha256sum -c -
sh /tmp/blood-install.sh --version 0.0.23
rm -f /tmp/blood-install.sh
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

*Note:* Blood `0.0.23` defaults to Haswell/Zen CPU tuning; set `BLOOD_CPU=generic` when building portable binaries for older or mixed CPUs.

### 3. Build & Validate

```bash
blood check --all-errors
blood lint pkg/ apps/
blood test --all-reaching
blood build --release xbeichen_proxy.main -o xbeichen_proxy
```

The resulting binary links dynamically only against system `libssl.so.3`, `libcrypto.so.3`, `libc.so.6` (plus `libm.so.6` under `BLOOD_CPU=generic`).

### 4. Configure with BeichenMC (Velocity v4 Modern Forwarding)

Generate a shared secret (matching the backend's forwarding secret):

```bash
openssl rand -hex 32 > forwarding.secret
chmod 600 forwarding.secret
```

Create a minimal `proxy.toml`:

```toml
bind = "0.0.0.0:25577"
motd = "<#e14b5a>BeichenMC <#ffffff>Proxy"
show-max-players = 500
online-mode = true
player-info-forwarding-mode = "modern"
forwarding-secret-file = "forwarding.secret"

[servers]
lobby = "127.0.0.1:25565"
try = ["lobby"]

[via]
enabled = true
min-protocol = 763
max-protocol = 779
default-backend-protocol = 778

[geyser]
enabled = false
bind = "0.0.0.0:19132"
transport = "both"
online-mode = true
username-prefix = "B_"
replace-spaces = "_"
```

Validate configuration and start the proxy (accepting the Minecraft EULA):

```bash
./xbeichen_proxy --config proxy.toml --data-dir ./vanilla-data --accept-eula --check-config
./xbeichen_proxy --config proxy.toml --data-dir ./vanilla-data --accept-eula
```

## CLI Flags & EULA Gate

```text
xbeichen_proxy [--config <proxy.toml|velocity.toml>] [--data-dir <dir>] [--accept-eula] [--check-config]
```

| Flag | Description |
|---|---|
| `--config`, `-c <path>` | Configuration file (default: `proxy.toml`, then `velocity.toml` in the working directory) |
| `--data-dir <dir>` | Runtime data directory (default: `$BEICHEN_DATA_DIR`, else `vanilla-data`) |
| `--accept-eula` | Accept the Minecraft EULA for this run |
| `--check-config` | Validate configuration (including EULA and secret checks) and exit |
| `--help`, `-h` | Show usage and exit |

Before binding sockets, the proxy checks for EULA agreement via any of:
1. `--accept-eula`
2. `BEICHEN_ACCEPT_EULA=1` (also accepts `true` or `yes`)
3. `eula=true` in `<config_dir>/eula.txt`

If none is set, the proxy writes a default `eula.txt` (`eula=false`) beside the config file and exits non-zero.

## Configuration Reference (`proxy.toml` / `velocity.toml`)

`beichenmc-proxy` reads standard Velocity-style TOML keys plus proxy extension sections. Unsupported security-sensitive modes fail closed at startup.

### Core & Routing

| Section / Key | Default | Notes |
|---|---|---|
| `bind` | `"0.0.0.0:25577"` | Java listener `host:port` |
| `motd` | `"<#e14b5a>XBeichen <#ffffff>Proxy"` | Server-list MOTD (legacy and hex/MiniMessage-style colors) |
| `show-max-players` | `500` | Reported max players in status JSON |
| `online-mode` | `false` | Mojang session verification for Java logins |
| `force-key-authentication` | `false` | Require player public key authentication |
| `player-info-forwarding-mode` | `"modern"` | `"modern"` (Velocity `v1–v4` HMAC-SHA256; Geyser uses `v4`), `"legacy"` (BungeeCord), or `"none"` |
| `forwarding-secret` | `""` | Inline forwarding secret (overrides `forwarding-secret-file`) |
| `forwarding-secret-file` | `"forwarding.secret"` | Secret file resolved relative to config directory; required for `"modern"` if no inline secret |
| `[servers].<name>` | — | Backend `host:port` entry (at least one backend is required) |
| `[servers].try` | `[]` | Ordered fallback/default backend list |
| `[forced-hosts].<host>` | — | Maps hostname to `["<server>"]` (first entry is used) |

### `[advanced]`

| Key | Default | Notes |
|---|---|---|
| `compression-threshold` | `256` | Packet compression threshold in bytes |
| `compression-level` | `2` | Zlib level (clamped to `0..=9`) |
| `login-ratelimit` | `3000` | Login rate-limit window (ms) |
| `connection-timeout` | `5000` | Backend connect timeout (ms) |
| `read-timeout` | `30000` | Idle read timeout (ms) |
| `haproxy-protocol` | `false` | Parse HAProxy PROXY protocol v1/v2 headers |
| `haproxy-trusted-proxies` | `[]` | Required non-empty allowlist when `haproxy-protocol = true` (fails closed) |
| `accepts-transfers` | `false` | Advertise server transfer support |
| `strip-chat-signing` | `false` | Downgrade signed chat/commands and clear `enforces_secure_chat` |
| `bungee-plugin-message-channel` | `true` | Enable `bungeecord:main` / `BungeeCord` messaging |

### `[via]` & `[via.backend-protocols]`

| Key | Default | Notes |
|---|---|---|
| `enabled` | `true` | Enable Java multi-version translation |
| `min-protocol` | `763` | Minimum accepted client protocol (Java 1.20) |
| `max-protocol` | `779` | Maximum accepted client protocol (Java 26.4.1) |
| `default-backend-protocol` | `778` | Default backend protocol (`778` for Java 26.4, `779` for Java 26.4.1; also inherited by `[geyser]`) |
| `[via.backend-protocols].<name>` | — | Per-backend protocol override |

### `[geyser]` (Native Bedrock 1.26.70 Bridge)

The Bedrock bridge inherits `[via].default-backend-protocol` when connecting to the backend (`778` for Minecraft 26.4 or `779` for Minecraft 26.4.1; falls back to `778` if `0`).

| Key | Default | Notes |
|---|---|---|
| `enabled` | `false` | Start native Bedrock listener alongside Java proxy |
| `bind` | `"0.0.0.0:19132"` | Bedrock bind address (`host:port`) |
| `transport` | `"both"` | `"raknet"`, `"nethernet"`, or `"both"` |
| `online-mode` | `true` | Verify Bedrock Xbox/OIDC identity |
| `auth-type` | — | Alias for `online-mode` (`"online"` or `"offline"`) |
| `username-prefix` | `"B_"` | ASCII prefix for Bedrock usernames (max 16 bytes) |
| `replace-spaces` | `"_"` | ASCII replacement for spaces in Bedrock usernames (max 16 bytes) |

### Fail-Closed Guards

| Section / Key | Allowed Value |
|---|---|
| `[auth].mode` | `"disabled"` only |

### Optional Addons & Staff-Only Moderation

| Section | Keys & Defaults |
|---|---|
| `[bans]` | `enabled = false`, `file = "punishments.json"` (built-in Pure-Blood local JSON moderation store persisted atomically under `<data-dir>`). Commands: `/ban`, `/tempban`, `/ipban`, `/unban`, `/pardon`, `/mute`, `/tempmute`, `/unmute`, `/warn`, `/kick`, `/check`, `/history`. Moderation actions log to console and notify **only** staff holding `ab.notify.<action>` / `ab.notify.*` / `beichen.mod.notify` / `beichen.proxy.admin` (never globally broadcast); `/check` and `/history` reply privately to the caller. Use `/alert` for global broadcasts. Enable `[luckperms].enabled = true` with `permissions.json` for in-game staff permissions and notifications. |
| `[antibot]` (alias `[anti-bot]`) | `enabled = false`, `max-connections-per-ip = 16`, `max-global-connections = 2000`, `connections-per-ip-per-minute = 30`, `ping-before-join = false`, `ping-ttl-secs = 120`, `blocked-ips = []` |
| `[limbo]` | `enabled = false`, `reconnect-on-backend-drop = true`, `verify-timeout-secs = 60`, `verify-cache-ttl-secs = 3600`, `reconnect-max-wait-secs = 180`, `brand = "XBeichen Proxy"` |
| `[skins]` | `enabled = false` (reads optional `<data-dir>/skins.json` and fetches Mojang session textures over HTTPS) |
| `[luckperms]` | `enabled = false`, `default-group = "default"` (reads optional `<data-dir>/permissions.json`) |
| `[plhide]` | `enabled = false`, `mode = "blacklist"`, `commands = []`, `bypass-permission = "beichen.plhide.bypass"` (enforced on serverbound command packets) |
| `[telemetry]` | `tcp-info-enabled = false`, `tcp-info-channel = "beichen:client_meta"`, `metrics-bind = ""` (Prometheus HTTP `GET /metrics`). Note: kernel `TCP_INFO` sampling currently returns `None` without libc FFI, while `client_meta` payloads and `/metrics` remain active. |

Additional built-in proxy commands include `/help`, `/list` (`/glist`), `/server`, `/hub` (`/lobby`), `/send`, `/alert`, `/stop` (`/end`, `/shutdown`), `/skin`, and `/viaver`.

## Runtime Data & Mappings

No Mojang or Bedrock runtime assets are committed to this repository. Supply them locally via `--data-dir` or `$BEICHEN_DATA_DIR` (extracted locally using your own licensed copy via `beichen-vanilla-extract`):

- `via/mappings.bin.zlib` — `BVIA0002` archive for Java `763–779` translation.
- `bedrock/mappings.bin.zlib` — `BCBM` v1 Bedrock mappings archive (optional versioned archives for Bedrock protocols `2225`/`2259`; flat `mappings.bin.zlib` fallback).
- `data/blocks.json` *(optional)* — Java block-state actor metadata for Bedrock block actors.
- `permissions.json` *(optional)* — Static group/permission definitions when `[luckperms].enabled = true` (includes `default`, `staff`, and `admin` groups with cycle-safe `group:` inheritance).
- `punishments.json` *(optional, auto-created on mutation)* — Local moderation store when `[bans].enabled = true`.
- `skins.json` *(optional)* — Local skin texture cache when `[skins].enabled = true`.
- `server-icon.png` *(optional)* — Looked up in the config directory first, then the data directory.

## OpenSSL 3 FFI Boundary

All production cryptography routes through `pkg/xb_ossl/ossl.blood` (`xb_ossl.Ossl`) and the minimal C shim (`pkg/xb_ossl/c_shim/xb_ossl.c`, mirrored at `c_shim/xb_ossl.c`), linked against system OpenSSL 3 (`libssl` and `libcrypto`).

Primitives exposed by `xb_ossl`:

- **CSPRNG & constant-time compare:** `RAND_bytes` (`xb_random`), `xb_equal`.
- **Digests, MACs & KDF:** SHA-1, SHA-256, MD5 (offline UUID v3), Minecraft `server_hash`, HMAC-SHA1, HMAC-SHA256 (Velocity forwarding), HKDF-SHA256 (`26.4+` session keys).
- **Symmetric stream ciphers:** AES-128-CFB8 (Java encryption) and AES-256-CTR (Bedrock batch encryption).
- **Asymmetric keys & signatures:** RSA-1024 (Java login encryption), X25519 (Java `26.4+` key derivation), P-384 ECDH + ES384 sign/verify, RS256 verify (Mojang OIDC/JWKS).
- **TLS / DTLS / HTTPS:** DTLS 1.2 (`ECDHE-ECDSA-AES128-GCM-SHA256`, `ECDHE-ECDSA-AES256-GCM-SHA384`, SRTP profiles for NetherNet), TLS 1.2+ server contexts, and bounded HTTPS `GET` (`xb_https_get` / `xb_https_get_ex`) for session, texture, and JWKS lookups.

## Testing & Hygiene Checks

```bash
blood check --all-errors
blood lint pkg/ apps/
blood test --all-reaching
blood build --release xbeichen_proxy.main -o xbeichen_proxy
./tools/check-eula.sh
```

- Verified under Blood `0.0.23`: `90/90` unit tests passing (`blood test --all-reaching`).
- `tools/mod_visibility_e2e.py` provides a live multi-client TCP E2E check for staff-only moderation visibility and `punishments.json` persistence across restarts.
- `tools/check-eula.sh` verifies the MIT notice in `LICENSE`, contributor git identity, absence of committed runtime assets/secrets/private host references, and absence of unapproved cryptography imports in `.blood` files.

## License

Licensed under the [MIT License](LICENSE) — `Copyright (c) 2026 BeichenMC Contributors`.
