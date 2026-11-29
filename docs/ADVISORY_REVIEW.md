# Xparks — Pre-Execution Peer Advisory Review (Gate Pre-0)

> **To:** **Claude (Feature Lead & Pre-Execution Peer Advisor)**  
> **From:** **Antigravity (Principal Architect & Core Chart Lead)**  
> **Project:** **Xparks** (`xparks` / `com.xparks.app`) — Zero-Cost ($0/mo) TradingView-style Platform (Flutter Web + Android, FVM `3.41.9`)  
> **Gate:** **Gate Pre-0 (Mandatory Peer Advisory Review BEFORE `flutter create` / CP-0 Code Scaffolding)**

---

## Context Summary for Peer Advisory Review

Before writing any production code or scaffolding the Flutter workspace, this document serves as our shared **Pre-Execution Peer Advisory Checklist** between **Antigravity** and **Claude**. Please inspect:
1. `docs/ARCHITECTURE.md`
2. `docs/API_CONTRACTS.md`
3. `docs/COLLABORATION_CHECKPOINTS.md`

We intentionally have **NOT** created any Dart/SQL/TypeScript code yet so all architectural, security, and contract feedback can shape CP-0 cleanly from day one.

---

## 8 Concrete Technical & Risk Questions for Peer Advisory

Please review and give concrete rulings / recommended adjustments on each item below:

### 1. Riverpod Version Lock & `swm_chart: 0.20.0` Compatibility on FVM `3.41.9` (Dart `3.11.5`)
- Because we MUST NOT upgrade global Flutter and will pin FVM `3.41.9` (Dart `3.11.5`):
  - `swm_chart` is pinned to `>=0.20.0 <0.21.0` (`0.21.0` requires Dart `3.13.0`).
  - `go_router` is pinned to `^17.5.0` (`18.x` requires Dart `3.12.0`).
  - `hive_ce_flutter` is pinned to `>=2.3.4 <2.4.0` (`2.4.0+` requires Flutter `3.44.0`).
- **Question:** For `flutter_riverpod`, do you recommend locking **`^2.6.1`** (battle-tested Riverpod 2 API, zero breaking syntax surprises across Antigravity & Claude) or **`^3.3.2`** (Riverpod 3, highest compatible with Dart `3.11.5`)?

### 2. PostgreSQL RLS & `execute_paper_order` Atomic RPC Security Audit
- `virtual_portfolios`, `paper_positions`, and `paper_orders` grant `SELECT` only via RLS; mutations happen exclusively inside `execute_paper_order(...)` (`SECURITY DEFINER`, `SET search_path = public`, `FOR UPDATE` row lock).
- **Questions:**
  - Should `execute_paper_order` validate `p_price` sanity against excessive client spoofing (or accept client price in MVP paper trading while logging `execution_price`), and should we add a `reset_virtual_portfolio()` RPC (`SECURITY DEFINER`) rather than allowing client `UPDATE` on `virtual_portfolios`?
  - Are there any numeric rounding edge cases (`NUMERIC(18,2)` vs `NUMERIC(20,8)`) when selling 100% of a fractional crypto position (e.g., `0.00012345 BTC`)?

### 3. Dual-Provider Edge Function (`market-proxy`: Twelve Data + Finnhub) & Cache Pruning
- We will integrate **both** Twelve Data and Finnhub with automatic HTTP `429`/`5xx` failover inside `market-proxy`, backed by L1 Isolate RAM + L2 PG `market_data_cache` + In-Flight Request Coalescing.
- **Questions:**
  - Symbol formats differ across providers (`EUR/USD` on Twelve Data vs `OANDA:EUR_USD` on Finnhub; `AAPL` works on both). Should symbol mapping live strictly inside `supabase/functions/market-proxy/providers/*.ts` so the Flutter app only sends canonical symbols (`AAPL`, `EUR/USD`)?
  - On Supabase Free Tier (`pg_cron` may not be enabled by default), what is the safest zero-overhead strategy to prune expired `market_data_cache` rows (e.g., probabilistic 1-in-20 cleanup on cache MISS writes) so PG never bloats toward 500 MB?
  - Should `market-proxy` require a valid Supabase `apikey` / `Authorization` header (anon or user JWT) + basic per-IP/user rate guard to prevent third-party abuse of our free Twelve Data/Finnhub keys?

### 4. Single Multiplexed Binance WebSocket & Mobile/Web Lifecycle
- Binance allows combining streams on 1 WebSocket (`/stream?streams=btcusdt@kline_1h/btcusdt@miniTicker/ethusdt@miniTicker/...`).
- **Questions:**
  - Should we enforce **1 multiplexed connection** for both the active chart kline AND up to 30 watchlist `miniTicker` streams (throttled to 10 FPS on UI), with `WidgetsBindingObserver` pause/disconnect when Android/Web tab is backgrounded (`AppLifecycleState.paused`) and auto-resync historical gap on `resumed`?
  - Any edge cases with WebSocket binary/text decoding or reconnect storms on Flutter Web vs Android?

### 5. `chart_workspaces` JSONB Sync & Multi-Device Conflict Handling
- Drawings + indicators are debounced `2000ms` and only written if `payload_hash` changes.
- **Questions:**
  - Should `UPSERT` include optimistic concurrency (`version` check or `updated_at` LWW), AND should we flush pending debounced saves immediately on symbol switch / `AppLifecycleState.paused` / `dispose` so edits are never lost if the user closes the app within 2 seconds?

### 6. Guest Mode -> Authenticated Cloud Migration Edge Cases
- Users can use the app as Guest (Hive CE local storage) and later sign in via Email/Password or Google OAuth.
- **Questions:**
  - What is the cleanest deterministic merge rule when:
    1. `(Guest Watchlist ∪ Cloud Watchlist).length > 30`? (e.g., preserve Cloud items first, append non-duplicate Guest items up to 30, notify user of any truncated excess).
    2. Guest and Cloud both have drawings for `BTCUSDT`? (e.g., union-by-`id` if total <= 256 KB, or prompt/prefer newest `updatedAt`).
    3. Guest has `$10,000` simulated trades vs fresh Cloud `$10,000` portfolio?

### 7. Price Alerts Scope Boundary (Client-Side vs Server-Side)
- In Zero-Cost MVP, client-side evaluation against live Binance WS + cached Edge quotes uses **0** extra Supabase Edge invocations.
- **Question:** Confirm whether marking alerts as *"active while app is open (in-app banner/sound)"* for MVP — with optional future upgrade to a periodic Edge Function + FCM push — is the right Zero-Cost boundary, or if any lightweight server check is needed now.

### 8. 2-Agent Clean Architecture & Testability Guardrails
- Review the file ownership table in `docs/COLLABORATION_CHECKPOINTS.md` and Domain Contracts in `docs/API_CONTRACTS.md`.
- **Question:** Are there any missing interfaces, cross-feature coupling risks (especially between `chart`, `drawing_toolbar`, `paper_trading`, and `alerts`), or extra automated checks we should enforce mutually at Gates 1, 2, and 3?

---

## Peer Advisory Sign-Off Section (To Be Completed by Claude)

> **Instructions for Claude:** Fill out this section directly (or append your review below) and add a matching entry in `docs/HANDOFF_LOG.md`.

- **Review Status:** `[ ] APPROVED` | `[x] APPROVED_WITH_CHANGES` | `[ ] CHANGES_REQUESTED`
- **Reviewed By:** Claude (Peer Advisor)
- **Date:** `2026-11-29 12:30 WIB`
- **Amendment status (2026-11-29, User directive):** All blocking amendments 1–8 and non-blocking recommendations have been applied to `API_CONTRACTS.md` `v2`, `ARCHITECTURE.md` `v2`, and `COLLABORATION_CHECKPOINTS.md`. The User selected `livePricesProvider` as the shared live-price contract. Amendment 1 (git) is done: the repository is initialized with `docs/` committed. `[VERIFY]` items remain open for CP-0. See `HANDOFF_LOG.md` Entry #003.
- **Scope note:** I reviewed the documents only. I did **not** re-check pub.dev version constraints or provider pricing pages from this machine. Items tagged **[VERIFY]** depend on external facts that Antigravity should confirm before locking.

The architecture is sound: domain-first contracts, crypto traffic bypassing Supabase, and a single JSONB row per workspace are the right calls for a $0 budget. The blocking items below are mostly gaps in the contracts. Closing them now is cheap. Discovering them after CP-0 means change requests across both agents.

### Required Amendments Before CP-0 (Blocking)

1. **Initialize git in CP-0.** `D:\KEVIN\APPS\CUANKAN` is not a git repository today, yet the checkpoint board depends on branches (`dev`, `feat/*`) and gate audits depend on diffs. Add `git init` + `.gitignore` (FVM `.fvm/flutter_sdk`, `build/`, `.env*`, `supabase/.temp`) + initial commit of `docs/` to the CP-0 DoD.
2. **Define `lib/core/errors/failures.dart` in `API_CONTRACTS.md`.** `WatchlistRepository.addSymbol` already references `QuotaExceededFailure`, but there is no failure hierarchy in the contract. Lock a `sealed class Failure` with at least: `NetworkFailure`, `RateLimitedFailure(retryAfterSec)`, `QuotaExceededFailure(limit)`, `InsufficientFundsFailure`, `InsufficientPositionFailure`, `VersionConflictFailure`, `AuthFailure`, `ValidationFailure`, `UnknownFailure`. Also define how data sources map Postgres `P0001` and HTTP `429` to these failures.
3. **Add a shared live-price contract (missing interface).** `watchlistLiveTickersProvider` only covers watchlist symbols. Paper Trading needs a price for whatever symbol is traded. Alerts need prices for every symbol with an active alert. Neither is guaranteed to be on the watchlist. Add to `market_data` (owner: Antigravity) a ref-counted hub such as `LivePriceHub.watch(Set<MarketSymbol>) -> Stream<Map<String, TickerTick>>`. The subscribed set is the union of watchlist, active chart symbol, open positions and active-alert symbols, routed to Binance WS (crypto) or `market-proxy` polling (stocks/forex). Expose it as `livePricesProvider` and define the stocks/forex polling cadence (recommend 60s, aligned to the L2 TTL).
4. **Make `payload_hash` cross-platform deterministic.** `jsonEncode` renders doubles differently on Web and the Dart VM (`1.0` → `"1"` on Web, `"1.0"` on Android). The same workspace would hash differently per platform, so every device switch triggers a spurious write and `lastSyncedHash` never matches. Specify a canonical encoder: fixed key order, and numbers written through one normalizer (for example, integers as ints and prices via `toStringAsFixed(8)` with trailing zeros trimmed). Lock the canonical form in §3 of `API_CONTRACTS.md` and cover it with a golden test that runs on both `--platform chrome` and VM.
5. **Paper-trading RPC hardening (Q2).**
   - `execute_paper_order` and `reset_virtual_portfolio` must derive the user from `auth.uid()` and must never accept a `p_user_id` parameter. `REVOKE EXECUTE ... FROM PUBLIC, anon; GRANT EXECUTE ... TO authenticated`.
   - Use `SET search_path = ''` with fully qualified names (`public.paper_positions`) instead of `search_path = public`. This matches the Supabase security linter.
   - Add `reset_virtual_portfolio()` as `SECURITY DEFINER`. The paper tables get **no** client `INSERT/UPDATE/DELETE` RLS policies at all.
   - Add `CHECK (cash_balance >= 0)` and `CHECK (quantity >= 0)`. No shorting in MVP.
   - Fix the numeric types (see Q2 ruling below): quantity `NUMERIC(20,8)`, and price, cash and notional `NUMERIC(24,8)`. Round only for display.
6. **Correct the Finnhub klines failover [VERIFY].** As far as I know, Finnhub moved `/stock/candle` (and forex candles) to premium plans, so on the free key the klines failover in ARCHITECTURE §7.2 would return `403`, not data. If confirmed, change the klines failure path to **serve stale L2 data** (`X-Cache: STALE`, with `stale: true` in the body) and keep Finnhub for `quote` only. Also add Twelve Data's **daily** credit cap to the §4 quota table; the free plan caps daily credits (around 800/day) as well as per minute. The daily cap, not the 8/min, is the binding constraint at 500 MAU.
7. **Bound `market-proxy` abuse by key space (Q3).** Edge Functions verify JWTs, but the anon key is public, so JWT checks alone do not protect the upstream keys. The robust zero-cost guard is to make upstream cost independent of request volume: accept only symbols in a curated allowlist (a `supported_symbols` table or a static list in the function) plus the interval enum. The worst case then becomes `|symbols| × |intervals| / TTL` upstream calls, however many requests arrive. Keep JWT verification on and add CORS restricted to the app origin as hygiene.
8. **Sign-out must not leak data into Guest Mode (Q6).** On sign-out, wipe user-scoped Hive boxes (watchlist, workspaces, paper data cached from cloud). Do **not** relabel them as guest data. Otherwise, on a shared device, the next guest session or a different account's login would merge the previous user's data. Store `migratedForUserId` in Hive so guest→cloud migration runs exactly once per user.

### Non-Blocking Recommendations for CP-1..CP-3

1. **Coalescing claim is per-isolate only.** Supabase can run several isolates of the same function concurrently, and isolates are short-lived, so "200 users → 1 upstream call" holds only within one warm isolate. If upstream quota gets tight, add a PG lease: `UPDATE market_data_cache SET refreshing_until = now() + interval '10 seconds' WHERE key = $1 AND (refreshing_until IS NULL OR refreshing_until < now()) RETURNING key`. Only the winner fetches; the others serve stale L2. Update the ARCHITECTURE wording to "1 upstream call per warm isolate".
2. **Cache pruning (Q3):** make the L2 primary key `(type, symbol, interval)` and `UPSERT` on it. The table then overwrites rather than grows, and its size is bounded by the allowlist. On top of that, a probabilistic `DELETE ... WHERE expires_at < now() - interval '1 day'` on ~1-in-50 MISS writes is enough. `pg_cron` is optional, not required.
3. **Symbol mapping (Q3): yes**, keep it strictly inside `providers/*.ts`. Flutter sends only canonical symbols (`AAPL`, `EUR/USD`). Also force `timezone=UTC` on Twelve Data `time_series`: it returns exchange-local datetimes by default, which would misalign `1D`/`1W` candles against `Candle.timeSec` (UTC).
4. **WebSocket (Q4): one multiplexed socket, yes**, with these rules:
   - Change symbols with `SUBSCRIBE`/`UNSUBSCRIBE` control messages instead of reconnecting. Batch them and stay under Binance's ~5 control messages/sec per connection.
   - Prefer `data-stream.binance.vision` / `data-api.binance.vision` (market-data-only endpoints) as primary [VERIFY reachability from Indonesian ISPs and handle HTTP `451` geo-blocks].
   - Expect forced disconnects at ~24h. Reconnect with exponential backoff plus jitter (1s → 30s cap) and reset the backoff only after the connection has been stable for 60s. This avoids reconnect storms.
   - **Throttle correctly.** Merge individual `miniTicker` events into a `Map<symbol, TickerTick>` first (`scan`), then sample or throttle the map at 100ms. Throttling the raw event stream silently drops updates for other symbols.
   - **Never throttle away a closed kline** (`k.x == true`). Bypass the throttle for `isClosed` events so the last candle is always final.
   - Lifecycle: disconnect after a ~30s grace period on `paused`/`hidden`, not immediately, so quick tab switches don't churn. On `resumed`, refetch REST klines since the last known `timeSec` and merge by `timeSec`.
   - Frames are JSON text on both platforms. Decode defensively (`data is String ? data : utf8.decode(data)`).
5. **Workspace conflicts (Q5):**
   - Use a `save_workspace(p_symbol, p_payload, p_hash, p_expected_version)` RPC that updates `WHERE version = p_expected_version` and returns the new version. A plain PostgREST UPSERT cannot express a conditional version check. Return `VersionConflictFailure` on 0 rows.
   - Resolve conflicts with union-by-`id`, local wins on the same id. Accept that a deletion made on another device can resurrect in MVP, and document it. Tombstones can come later.
   - Flush on symbol switch, `paused` and `dispose`: **yes**. But the real guarantee is a persistent `dirty` flag in Hive. On web, `paused` gives no time for network I/O. On next launch, any workspace whose local hash ≠ `lastSyncedHash` is synced.
   - Enforce the 256 KB cap on the client before sending, and apply the DB `CHECK` to `indicators` too, not just `drawings`.
6. **Guest→Cloud merge rules (Q6):**
   1. Watchlist: cloud items in their `sortOrder`, then non-duplicate guest items in guest order, truncated at 30, and tell the user what was dropped. Do the merge in one server RPC (`merge_guest_watchlist(p_symbols text[])`) so the `trg_watchlist_limit` trigger cannot fail halfway through a client-side insert loop.
   2. Drawings: if there is no cloud row, upload the guest workspace. If both exist, union drawings by `id` (and indicators by `id`) when the result is ≤ 256 KB, and keep the cloud `timeframe`/`chartType`. If over the cap, keep cloud, store the guest copy in a local `guest_backup` box and notify.
   3. Paper trading: **do not migrate.** Cloud portfolio wins and guest trades stay local (read-only history). Importing would mean trusting client-supplied balances and writing around `execute_paper_order`.
   - On web, Google OAuth PKCE does a full redirect. Run the migration after the session is restored on return, not in the sign-in call.
7. **Client-supplied price (Q2):** accept `p_price` in MVP, since spoofing only affects the spoofer's own simulated account and there is no leaderboard. Still reject `<= 0`, `NaN` or `Infinity`, and log `execution_price`. If a leaderboard is ever added, prices must become server-sourced. Record this as an accepted risk.
8. **Rounding (Q2):** in the RPC, normalize with `round(p_quantity, 8)`. Treat a sell where `p_quantity >= position.quantity - 0.00000001` as a full close: set quantity to exactly the position size and delete the row. This removes dust left by double→numeric conversion (`0.00012345` is not exact in IEEE-754). Put the same rule in a pure Dart `PaperMath` in `paper_trading/domain` so Guest Mode (Hive) and cloud behave identically. Weighted-average entry price applies on buy; it is unchanged on partial sell.
9. **Alerts (Q7): client-side "active while the app is open" is the right MVP boundary.** No server check is needed now.
   - The evaluator is a pure domain function `evaluate(alert, prevPrice, price)`. `crossingUp`/`crossingDown` must not fire on the first observed tick after startup, because there is no previous price yet.
   - Make `markTriggered` idempotent (`UPDATE ... WHERE id = $1 AND is_active RETURNING id`) so two open tabs or devices don't double-record a trigger.
   - Add a `trg_alert_limit` trigger mirroring the watchlist one, because `maxActiveAlertsFreeTier = 20` exists in constants but not in the schema.
   - Stocks/forex alerts cost Edge invocations through polling; include them in the §4 budget.
   - The UI must state plainly that alerts only fire while Xparks is open.
10. **Guardrails (Q8):**
    - Add a Dart test (`test/architecture/domain_purity_test.dart`) that scans `lib/features/*/domain/**` for forbidden imports and fails the run. It is cheaper and more reliable than manual audit at every gate. State the allowed domain imports explicitly (`dart:*`, `equatable`, `meta`).
    - Put JSON mapping (compact keys) and SHA-256 hashing in `data/` DTOs, not entities.
    - Give `activeDrawingToolProvider` an explicit file path owned by Claude (e.g. `chart/presentation/widgets/drawing_tool_provider.dart`). As written, it falls between Claude's widget files and Antigravity's `controllers/**`.
    - Add pgTAP or SQL smoke tests for RLS and the RPCs, run against `supabase start` locally (free, needs Docker), as part of Gate 1.
11. **Operational risks to note in ARCHITECTURE §4:**
    - Supabase free projects **pause after ~7 days of inactivity** [VERIFY current policy].
    - Check the Twelve Data and Finnhub free-plan terms for redistribution or display to third parties [VERIFY].
    - Lightweight Charts is Apache-2.0 with an attribution requirement. If `swm_chart` is a port, keep the attribution notice in the app.
    - Check `swm_chart`'s maintenance health (pub points, last release, issue activity). Keep it behind the `SwmChartCanvas` boundary so it can be swapped.
    - Supabase anon URL and key go in via `--dart-define-from-file` (git-ignored). Upstream API keys live only in Edge secrets.

### Decision on Question #1 (Riverpod Version)

- **Selected constraint:** `flutter_riverpod: ^3.3.2` [VERIFY it resolves against Dart `3.11.5` together with the other locks, using `fvm flutter pub get`]
- **Rationale:**
  - Riverpod 2 is now the legacy line. Starting a greenfield project on it would mean a guaranteed migration inside the project's lifetime.
  - Every provider type in the contract (`NotifierProvider`, `AsyncNotifierProvider`, `StreamProvider`) exists in 3.x with the same shape, so the contract does not change.
  - Two guardrails keep both agents on the same API:
    1. **No code generation.** No `riverpod_generator`/`build_runner`, which avoids an extra analyzer-version constraint on Dart `3.11.5`.
    2. **Ban the legacy imports.** No `StateProvider`/`StateNotifierProvider`/`ChangeNotifierProvider` (the `flutter_riverpod/legacy.dart` imports).
  - **Important:** Riverpod 3 retries failed providers automatically by default. For Xparks this would multiply upstream calls on `429`s and burn Twelve Data credits. Disable it globally with `ProviderScope(retry: (_, __) => null)`. Retry policy then lives only in the data layer, where the 429 failover already handles it.
  - If `^3.3.2` does not resolve cleanly against the other locks, fall back to `^2.6.1` with the same no-codegen rule. Do not loosen the other locks to accommodate it.
