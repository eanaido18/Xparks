# Xparks — Architecture & Zero-Cost Scalability Blueprint

> **Project:** Xparks (`xparks` / `com.xparks.app`)  
> **Target Platforms:** Flutter Web & Flutter Android (Single Codebase, Clean Architecture `feature-first`)  
> **Operating Cost Target:** **$0/month for MVP** (Supabase Free Tier + Public APIs + Client-Side Offloading)  
> **SDK Policy:** **FVM Only (`3.41.9` / Dart `3.11.5`)** — NEVER upgrade global Flutter SDK.  
> **Document Status:** `v2.1` — Gate Pre-0 **APPROVED_WITH_CHANGES** + CP-0 Foundation executed on `dev` (`HANDOFF_LOG.md` Entry #004).

---

## 1. Core Architectural Principles

1. **Zero-Cost Optimization ($0/mo MVP):**
   - Maximize Supabase Free Tier (`500 MB` PostgreSQL DB, `2 GB` Egress/month, `500,000` Edge Function invocations/month).
   - Zero dedicated backend servers, zero paid chart licenses, zero paid Redis instances.
2. **Client-Side Offloading:**
   - Technical indicators (**EMA, SMA, Bollinger Bands, RSI, Volume**) are calculated locally in Pure Dart (`O(n)`) on the user's device.
   - Chart rendering uses **`swm_chart`** (native Dart `CustomPainter` port of TradingView Lightweight Charts), avoiding WebViews, iframe CORS issues, and server rendering.
   - Crypto REST & WebSocket connections go **Client <-> Binance Public API directly**, consuming **0 bytes** of Supabase bandwidth.
3. **Aggressive Multi-Layer Caching & Rate-Limit Protection:**
   - **Client L0 Cache (`hive_ce_flutter`):** Caches historical OHLCV candles, watchlist items, and guest workspace/portfolio locally with TTL & LRU eviction.
   - **Edge L1 Cache (Deno Isolate RAM):** Sub-5ms response inside `market-proxy` (LRU cap 500 keys).
   - **Edge L2 Cache (PostgreSQL `market_data_cache`):** Survives Deno cold starts.
   - **In-Flight Request Coalescing:** concurrent requests for `AAPL:1D` during a cache miss trigger **1 upstream call per warm isolate**. Across isolates, a PG lease (`market_data_cache.refreshing_until`) lets only one isolate refresh a key; the others serve stale L2.
   - **Dual-Provider Failover (Twelve Data + Finnhub):** quotes fail over Finnhub ↔ Twelve Data on HTTP `429` / `5xx`. Klines fail over Twelve Data → **stale L2 cache** (verified: Finnhub `/stock/candle` & `/forex/candle` are premium-only).
   - **Bounded Key Space:** `market-proxy` serves only symbols in `supported_symbols` and the interval enum, so worst-case upstream calls = `|symbols| × |intervals| / TTL`, independent of request volume or abuse.
4. **Decoupled Data Layer (Repository Pattern):**
   - UI and Domain layers depend strictly on abstract repositories (`MarketDataRepository`, `WorkspaceRepository`, `AuthRepository`, etc.). Upgrading from free-tier APIs to Polygon/Bloomberg/Binance VIP later requires swapping only `data/datasources/` implementations.
5. **Single Live-Price Source:** every live price in the app (Watchlist, Paper Trading, Alerts, chart header) comes from one ref-counted `LivePriceHub` exposed as `livePricesProvider` (see `API_CONTRACTS.md` §2.1, §5).

---

## 2. FVM & Verified Dependency Lock Policy

Local FVM environments verified on workspace host:
- `3.41.9` (Dart `3.11.5`) — **Selected Project SDK**
- `3.38.0` (Dart `3.10.0`)

All CLI commands MUST invoke `fvm flutter ...` or `fvm dart ...` (`.fvmrc` pinned to `3.41.9` during CP-0).

### Verified `pubspec.yaml` Constraints (Compatible with Flutter `3.41.9` / Dart `3.11.5`)

| Package | Locked Constraint | Reason / Verification |
| :--- | :--- | :--- |
| `swm_chart` | `>=0.20.0 <0.21.0` | `0.21.0` requires Dart `3.13.0` / Flutter `>=3.47.0`; `0.20.0` targets Dart `^3.8.0` / Flutter `>=3.32.0`. |
| `flutter_riverpod` | `>=3.3.2 <3.4.0` | Verified resolved `3.3.2` on FVM `3.41.9` / Dart `3.11.5`. No codegen, no `legacy.dart` imports, `ProviderScope(retry: (_, __) => null)`. |
| `go_router` | `^17.5.0` | `18.x` requires Flutter `>=3.44.0`; `17.5.0` targets Dart `^3.10.0` / Flutter `>=3.38.0`. |
| `supabase_flutter` | `^2.18.3` | Stable release targeting Dart `>=3.9.0 <4.0.0` / Flutter `>=3.35.0`. |
| `hive_ce_flutter` | `>=2.3.4 <2.4.0` | `2.4.0+` requires Flutter `>=3.44.0`; `hive_flutter: ^1.1.0` is legacy (`<3.0.0`). |
| `dio` | `^5.11.1` | HTTP client with interceptors & timeout control. |
| `web_socket_channel` | `^3.0.3` | Cross-platform WebSocket (Web + Android). |
| `rxdart` | `^0.28.0` | `throttleTime(100ms, leading: true, trailing: true)` for 10 FPS cap. |
| `equatable` | `^2.0.7` | Value equality for Pure Dart entities. |
| `crypto` | `^3.0.6` | SHA-256 `payload_hash` for workspace delta sync. |
| `intl` | `^0.20.2` | Currency, date, and OHLCV number formatting. |

---

## 3. High-Level System Architecture & Data Flows

### 3.1 System Topology

```mermaid
flowchart TB
    subgraph Client["Client Device (Flutter Web & Android - Single Codebase)"]
        UI["Responsive Dark UI (#131722)\n(Web Multi-Pane >=1024px / Mobile Tabs <1024px)"]
        Chart["swm_chart Engine\n(Native CustomPainter 60fps)"]
        Ind["Client Indicator Engine\n(EMA, SMA, BB, RSI, Volume - Pure Dart O(n))"]
        State["Riverpod State + 10 FPS Throttle\n(throttleTime 100ms + 2s Debounce)"]
        Hive[("Hive CE Local Cache\n(OHLCV TTL + Watchlist + Guest Mode)")]
        Repo["Decoupled Repository Layer\n(MarketDataRepo / WorkspaceRepo)"]

        UI <--> State
        State --> Chart
        State <--> Ind
        State <--> Repo
        Repo <--> Hive
    end

    subgraph Crypto["Binance Public API (Direct Client - $0 Supabase Bandwidth)"]
        BRest["REST /api/v3/klines\n(data-api.binance.vision <-> api.binance.com)"]
        BWS["Multiplexed WebSocket via LivePriceHub\n(1 Socket, SUBSCRIBE/UNSUBSCRIBE: Active Kline +\nwatchlist ∪ positions ∪ alerts miniTickers)"]
    end

    subgraph Supabase["Supabase Free Tier ($0/mo: 500MB DB | 2GB Egress | 500k Edge)"]
        Auth["Supabase Auth\n(Email/Pass + Google OAuth PKCE)"]
        Edge["Edge Function: market-proxy\n(L1 Deno RAM + Coalescing + 429 Failover)"]
        PG[("PostgreSQL + RLS\nJSONB Workspaces, Watchlists,\nAlerts, Paper Trading, L2 Cache")]
    end

    subgraph ExtAPI["Secondary APIs (Stocks & Forex - Free Tier)"]
        TD["Twelve Data API\n(Klines primary, timezone=UTC / Quote failover)"]
        FH["Finnhub API\n(Quote primary only)"]
    end

    Repo -- "Direct HTTP (0 Supabase Egress)" --> BRest
    Repo <-- "Direct WSS (0 Supabase Egress)" --> BWS
    Repo -- "Auth & Delta Sync Only" --> Auth
    Repo -- "Debounced 2s save_workspace RPC (version check)" --> PG
    Repo -- "Stocks/Forex Only (allowlisted symbols)" --> Edge
    Edge <-- "L2 Cache + refresh lease (TTL 60s / 1h)" --> PG
    Edge -- "Klines MISS / Quote failover" --> TD
    Edge -- "Quote MISS" --> FH
```

### 3.2 Debounced Auto-Save (2s), Delta Hash & Guest Mode Flow

```mermaid
sequenceDiagram
    actor User
    participant ChartUI as ChartScreen (swm_chart)
    participant Local as Hive CE (Local)
    participant Sync as WorkspaceSyncController
    participant DB as Supabase PostgreSQL (JSONB)

    User->>ChartUI: Draw Trendline / Fibo / Toggle Indicator
    ChartUI->>Local: Instant local save + isDirty=true (0ms, works in Guest Mode)
    ChartUI->>Sync: Reset 2000ms Debounce Timer
    Note over Sync: While user drags anchors,<br/>0 database writes occur.<br/>Symbol switch / paused / dispose flush immediately.
    Sync->>Sync: Canonical SHA-256 payloadHash vs lastSyncedHash
    alt Logged In AND payloadHash != lastSyncedHash
        Sync->>DB: save_workspace(payload, hash, expected_version)
        alt version matches
            DB-->>Sync: new version
            Sync->>Local: isDirty=false, lastSyncedHash=hash
        else VERSION_CONFLICT
            DB-->>Sync: P0001 VERSION_CONFLICT
            Sync->>DB: fetch remote, union-by-id merge, retry once
        end
    else Guest Mode OR Hash Unchanged
        Note over Sync: Skip network call (0 Egress, 0 PG Writes)
    end
    Note over Sync,Local: On next launch: syncDirtyWorkspaces()<br/>covers writes lost when web tab closed mid-debounce
```

---

## 4. Supabase Free Tier Quota Budget Math (500 MAU Projection)

| Resource | Free Tier Cap | Xparks Optimization Strategy | Est. Usage (500 MAU) | Safety Margin |
| :--- | :--- | :--- | :--- | :--- |
| **Database Storage** | `500 MB` | All drawings & indicators per `(user_id, symbol)` stored in **1 `JSONB` row** (~5–15 KB/row, hard constraint `<= 256 KB`). Zero historical candles stored in PG (client Hive only). Expired `market_data_cache` rows pruned automatically. | ~45–80 MB | **> 84% free** |
| **Database Egress** | `2 GB / month` | 100% Crypto data (Binance REST + WS) bypasses Supabase completely (**0 bytes** egress). Cloud sync sends only changed JSONB deltas. | ~150–300 MB / mo | **> 85% free** |
| **Edge Invocations** | `500,000 / month` | Invoked ONLY for Stocks & Forex (`market-proxy`): chart klines + `LivePriceHub` quote polling every `60s` for stocks/forex in watchlist ∪ positions ∪ active alerts. Client Hive TTL cache eliminates ~80% repeat kline calls. | ~60,000–150,000 / mo *(quote polling is the variable term: ~60 calls/hour per open session with ≥1 stock/forex symbol)* | **> 70% free** |
| **Twelve Data** | `8 req/min` **and `800 credits/day`** *(verified)* | Daily cap (midnight UTC reset) is the binding constraint. Klines only (quotes go to Finnhub first). L1 + L2 cache + refresh lease + allowlist bound total calls; exhaustion → stale L2. | Bounded by `|supported_symbols| × |intervals| / TTL` | **Protected (stale fallback)** |
| **Finnhub** | `60 req/min` | Quotes only. L2 `60s` TTL means ≤ 1 call/min per allowlisted symbol. | ≤ `|supported_symbols|` / min | **Protected** |

---

## 5. Clean Architecture Folder Structure (`feature-first`)

Strict Dependency Rule: **`presentation` -> `domain` <- `data`**.  
`lib/features/*/domain/` MUST remain **100% Pure Dart** (zero imports from `flutter`, `supabase_flutter`, `hive_ce`, `dio`, or `swm_chart`).

```text
d:\KEVIN\APPS\CUANKAN\
├── .fvmrc                                  # {"flutter": "3.41.9"}
├── .gitignore                              # .fvm/flutter_sdk, build/, .env*, env/*.json, supabase/.temp
├── env/                                    # --dart-define-from-file (git-ignored): SUPABASE_URL, SUPABASE_ANON_KEY
├── docs/                                   # Shared 2-agent collaboration & peer advisory docs
│   ├── ARCHITECTURE.md
│   ├── API_CONTRACTS.md
│   ├── COLLABORATION_CHECKPOINTS.md
│   ├── ADVISORY_REVIEW.md
│   └── HANDOFF_LOG.md
├── supabase/
│   ├── config.toml
│   ├── migrations/
│   │   └── 0001_initial_schema.sql
│   └── functions/
│       └── market-proxy/
│           ├── index.ts
│           ├── cache.ts
│           └── providers/
│               ├── twelvedata.ts
│               └── finnhub.ts
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── core/
│   │   ├── bootstrap/app_bootstrap.dart
│   │   ├── config/env_config.dart
│   │   ├── constants/
│   │   │   ├── app_colors.dart             # #131722 bg, #1E222D surface, #26a69a bull, #ef5350 bear
│   │   │   └── quota_limits.dart           # maxWatchlist=30, debounce=2000ms, throttle=100ms
│   │   ├── errors/failures.dart            # sealed Failure hierarchy (API_CONTRACTS §1.1)
│   │   ├── network/dio_client.dart
│   │   ├── router/app_router.dart
│   │   ├── storage/hive_boxes.dart
│   │   └── utils/
│   │       ├── debouncer.dart
│   │       └── responsive_layout.dart
│   └── features/
│       ├── auth/                           # [Owner: Claude]
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       ├── market_data/                    # [Owner: Antigravity]
│       │   ├── domain/
│       │   └── data/
│       ├── chart/                          # [Owner: Antigravity (Core/Sync) + Claude (Toolbars UX)]
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       ├── watchlist/                      # [Owner: Claude]
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       ├── alerts/                         # [Owner: Claude]
│       │   ├── domain/
│       │   ├── data/
│       │   └── presentation/
│       └── paper_trading/                  # [Owner: Claude]
│           ├── domain/
│           ├── data/
│           └── presentation/
├── test/
│   ├── architecture/domain_purity_test.dart  # fails on forbidden imports in domain/
│   └── features/...
├── supabase/tests/                         # pgTAP / SQL smoke tests for RLS & RPCs (Gate 1)
└── pubspec.yaml
```

---

## 6. Database Schema Draft (`0001_initial_schema.sql`)

Key zero-cost & integrity guarantees to be created in CP-1A. Full RPC/trigger contract: `API_CONTRACTS.md` §3.3. Summary:
- **RPC baseline:** every function is `SECURITY DEFINER`, `SET search_path = ''` with fully qualified names, user from `auth.uid()` only, `EXECUTE` revoked from `PUBLIC, anon` and granted to `authenticated`.
- **`profiles`**: 1:1 with `auth.users`, stores preferences JSONB.
- **`chart_workspaces`**: 1 row per `(user_id, symbol)`, compact `drawings` + `indicators` JSONB, `payload_hash`, optimistic `version`; `CHECK` ≤ 256 KB on **both** JSONB columns. Writes only via `save_workspace(...)` (conditional on `version`).
- **`watchlists`**: `trg_watchlist_limit` → max **30** (`P0001 QUOTA_WATCHLIST`). Guest merge via `merge_guest_watchlist(...)` in one transaction.
- **`price_alerts`**: `trg_alert_limit` → max **20 active** (`P0001 QUOTA_ALERTS`); partial index `(symbol, is_active) WHERE is_active`; idempotent `mark_alert_triggered(...)`.
- **`virtual_portfolios` (`$10,000`), `paper_positions`, `paper_orders`**: auto-provisioned by `handle_new_user()`; `SELECT`-only RLS, no client write policies; mutations only via `execute_paper_order(...)` and `reset_virtual_portfolio()` (`FOR UPDATE` row locks). Types: quantity `NUMERIC(20,8)`; price/cash/notional `NUMERIC(24,8)`; `CHECK` cash ≥ 0, quantity ≥ 0. Full-close rule removes dust rows.
- **`market_data_cache`**: PK `(type, symbol, interval)` so writes overwrite instead of growing; `refreshing_until` lease column; `RLS deny all`, `service_role` only. ~1-in-50 MISS writes run `DELETE ... WHERE expires_at < now() - interval '1 day'` (`pg_cron` optional).
- **`supported_symbols`**: stocks/forex allowlist used by `market-proxy` and symbol search; public `SELECT`, no client writes.

---

## 7. Dual-Provider Edge Function Design (`market-proxy`)

Routing & Failover Policy for Stocks & Forex:
1. **`type=quote`:** Prefer **Finnhub** (`60 req/min`, verified stock & forex quotes supported on free tier); fail over to **Twelve Data** on HTTP `429`/`5xx` or unknown symbol; then stale L2 (`X-Cache: STALE`).
2. **`type=klines`:** **Twelve Data** `time_series` with `timezone=UTC`; on `429`/`5xx`/daily-credit exhaustion serve **stale L2** (`stale: true`). Finnhub candles are not used (verified premium-only).
3. **Cache Priority:** `L1 Isolate RAM` -> `L2 PostgreSQL market_data_cache` -> refresh lease (`refreshing_until`) -> `In-Flight Coalesced Upstream Fetch` (per isolate) -> stale L2.
4. **TTL:** `60s` for `quote` and intraday klines (`1m`–`4H`); `3600s` for `1D` and `1W`.
5. **Symbol Mapping:** canonical symbols only from Flutter (`AAPL`, `EUR/USD`); provider formats mapped strictly inside `providers/*.ts`.
6. **Security:** `verify_jwt = true`; regex `^[A-Z0-9./:-]{1,20}$` **and** `supported_symbols` allowlist; CORS restricted to `ALLOWED_ORIGINS`; API keys only in Edge secrets, never in the Flutter client.

---

## 7A. Live Prices & Binance WebSocket Rules (`LivePriceHub`, Owner: Antigravity)

1. **One multiplexed socket** to `data-stream.binance.vision` (fallback `stream.binance.com:9443`). Verified from Indonesia host: `data-api.binance.vision` returned **HTTP 200** while `api.binance.com` timed out; keep fallback + HTTP `451` handling. REST: `data-api.binance.vision` → `api.binance.com`.
2. **Subscription set** = union of all active `LivePriceLease`s (watchlist ∪ open positions ∪ active-alert symbols ∪ active chart symbol) + the active kline stream. Changes go through `SUBSCRIBE`/`UNSUBSCRIBE` control frames, batched, ≤ 5 control messages/sec. Never reconnect just to change symbols.
3. **Throttle correctly:** `scan` individual `miniTicker` events into `Map<symbol, TickerTick>` first, then `throttleTime(100ms, leading: true, trailing: true)` on the map. Closed klines (`k.x == true`) bypass the throttle.
4. **Reconnect:** exponential backoff + jitter `1s → 30s`, reset only after 60s stable; expect the ~24h forced disconnect.
5. **Lifecycle:** on `paused`/`hidden`, disconnect after `30s` grace; on `resumed`, reconnect and call `getCandlesSince(lastTimeSec)`, merging by `timeSec`.
6. **Decoding:** `data is String ? data : utf8.decode(data as List<int>)` on both platforms.
7. **Stocks/Forex:** polled via `market-proxy` `type=quote` every `60s` only while at least one lease includes them.

## 7B. Price Alerts Boundary (MVP)

- Evaluated client-side by the pure `AlertEvaluator` against `livePricesProvider`, **only while the app is open**. The UI states this plainly.
- No crossing fires on the first tick after startup (no previous price yet).
- `mark_alert_triggered` is idempotent across tabs and devices.
- Future (post-MVP): `pg_cron` + Edge Function server evaluation + FCM push.

## 7C. Auth, Guest Mode & Migration

- Guest data lives in guest-scoped Hive boxes. After sign-in (and after the PKCE redirect on web), `GuestMigrationService.migrateIfNeeded` runs once per user, guarded by `migratedForUserId`. It applies the merge rules in `API_CONTRACTS.md` §3.2.
- Paper trading is **never** migrated: guest data is archived read-only.
- **Sign-out wipes all user-scoped Hive boxes.** They are never converted to guest data, which prevents cross-account leakage on shared devices.

---

## 8. Responsive UI/UX Specification

- **TradingView Dark Theme (`app_colors.dart`):**
  - Scaffold Background: `#131722`
  - Panel / Surface: `#1E222D`
  - Hairline Divider / Grid: `#2A2E39`
  - Bullish Candle / Buy: `#26a69a`
  - Bearish Candle / Sell: `#ef5350`
  - Primary Accent: `#2962FF`
  - Primary Text: `#D1D4DC` | Muted Text: `#787B86`
- **Breakpoints (`responsive_layout.dart`):**
  - **Web / Desktop (`>= 1024px`):** 3-pane layout — Left Drawing Toolbar (`48px`) | Center `swm_chart` + Top Bar + Collapsible Bottom Paper Trading Drawer | Right Watchlist & Alerts Panel (`300px`).
  - **Tablet (`768px..1023px`):** 2-pane layout — Chart + collapsible right drawer for Watchlist/Trade/Alerts.
  - **Mobile / Android (`< 768px`):** Full-screen Chart + compact OHLCV crosshair header + Bottom `NavigationBar` (`Chart`, `Watchlist`, `Trade`, `Alerts`).

---

## 9. Operational Risks & Accepted Trade-offs

| Risk | Mitigation / Status |
| :--- | :--- |
| Supabase Free projects pause after ~7 days of inactivity *(verified)* | Data preserved & restorable within 1 year; document for MVP, add weekly keep-alive DB query if needed before public launch. |
| Twelve Data / Finnhub free-plan terms restrict redistribution/external display *(verified)* | Both free tiers are personal/evaluation-only; upgrade to commercial plans before public commercial launch. Repository pattern keeps provider swap isolated. |
| `swm_chart` maintenance health *(verified)* | `160/160` pub points, `4,183` 30-day downloads, `0.20.0` active. Kept behind `SwmChartCanvas` boundary so it can be swapped. |
| Lightweight Charts is Apache-2.0 with an attribution requirement | If `swm_chart` is a port, ship the attribution notice in the app's About/Licenses screen. |
| Client-supplied paper-trade price can be spoofed | Accepted for MVP (only affects own simulated account, no leaderboard). Server-sourced price required before any leaderboard. |
| Drawing deleted on one device may reappear after a conflict merge | Accepted for MVP (no tombstones). |
| Alerts do not fire when the app is closed | Accepted for MVP and stated in the UI; server evaluation is post-MVP. |
| Secrets | Supabase URL and anon key via `--dart-define-from-file env/*.json` (git-ignored). Provider keys only in Supabase Edge secrets. |
