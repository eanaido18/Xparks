# Xparks — Locked API, Domain & Schema Contracts

> **Purpose:** Single source of truth for **Antigravity** and **Claude** so parallel feature development stays 100% compatible.  
> **Change Rule:** Any modification to contracts below after **CP-0** MUST go through Mutual Peer Review (Antigravity & Claude) and be recorded in `HANDOFF_LOG.md`.  
> **Revision:** `v2` — Gate Pre-0 amendments applied (see `ADVISORY_REVIEW.md`, `HANDOFF_LOG.md` Entry #003).

---

## 1. Core Constants & Quota Limits (`lib/core/constants/quota_limits.dart`)

```dart
abstract final class QuotaLimits {
  static const int maxWatchlistFreeTier = 30;
  static const int maxActiveAlertsFreeTier = 20;
  static const int workspaceSaveDebounceMs = 2000;
  static const int wsUiThrottleMs = 100; // 10 FPS max UI update rate
  static const int maxWorkspaceJsonBytes = 262144; // 256 KB (drawings + indicators, client-enforced before send)
  static const int candleCacheTtlIntradaySec = 60;
  static const int candleCacheTtlDailySec = 3600;
  static const int hiveCandleCacheMaxEntries = 50; // LRU cap
  static const double initialVirtualBalanceUsd = 10000.00;

  // Added in v2
  static const int stocksForexPollSec = 60;          // LivePriceHub polling cadence for market-proxy quotes (= L2 TTL)
  static const int wsBackgroundGraceSec = 30;        // disconnect WS only after 30s in paused/hidden
  static const int wsReconnectMinMs = 1000;          // exponential backoff + jitter
  static const int wsReconnectMaxMs = 30000;
  static const int wsStableResetSec = 60;            // backoff resets only after 60s stable
  static const int quantityScale = 8;                // quantity decimals (NUMERIC(20,8))
  static const double quantityEpsilon = 0.00000001;  // sell >= position - eps => full close
}
```

### 1.1 Failure Hierarchy (`lib/core/errors/failures.dart`)

Pure Dart. Data sources MUST map errors to these; presentation never sees raw `PostgrestException` / `DioException`.

```dart
sealed class Failure {
  final String message;
  const Failure(this.message);
}

final class NetworkFailure extends Failure { const NetworkFailure([super.message = 'Network error']); }
final class RateLimitedFailure extends Failure {
  final int retryAfterSec;
  const RateLimitedFailure(this.retryAfterSec, [super.message = 'Rate limited']);
}
final class QuotaExceededFailure extends Failure {
  final int limit;
  const QuotaExceededFailure(this.limit, [super.message = 'Free tier limit reached']);
}
final class InsufficientFundsFailure extends Failure { const InsufficientFundsFailure([super.message = 'Insufficient virtual cash']); }
final class InsufficientPositionFailure extends Failure { const InsufficientPositionFailure([super.message = 'Insufficient position']); }
final class VersionConflictFailure extends Failure { const VersionConflictFailure([super.message = 'Workspace changed on another device']); }
final class AuthFailure extends Failure { const AuthFailure([super.message = 'Authentication failed']); }
final class ValidationFailure extends Failure { const ValidationFailure([super.message = 'Invalid input']); }
final class UnknownFailure extends Failure { const UnknownFailure([super.message = 'Unexpected error']); }
```

**Error mapping table (data layer):**

| Source | Signal | Failure |
| :--- | :--- | :--- |
| Postgres | `P0001` + message prefix `QUOTA_` (e.g. `QUOTA_WATCHLIST`, `QUOTA_ALERTS`) | `QuotaExceededFailure` |
| Postgres | `P0001` + `INSUFFICIENT_FUNDS` | `InsufficientFundsFailure` |
| Postgres | `P0001` + `INSUFFICIENT_POSITION` | `InsufficientPositionFailure` |
| Postgres | `P0001` + `VERSION_CONFLICT` | `VersionConflictFailure` |
| Postgres | `P0001` + `INVALID_` prefix / `23514` (check violation) | `ValidationFailure` |
| HTTP | `429` (body `retryAfterSec`) | `RateLimitedFailure` |
| HTTP | `400` | `ValidationFailure` |
| HTTP | `401` / `403` / Supabase `AuthException` | `AuthFailure` |
| HTTP | timeout / socket / `5xx` / `502` | `NetworkFailure` |

---

## 2. Pure Dart Domain Contracts (`lib/features/*/domain/`)

> **Rule:** Allowed imports inside `domain/` are **only** `dart:*` (except `dart:io`/`dart:html`/`dart:ui`), `package:equatable`, `package:meta`, `lib/core/errors/failures.dart`, `lib/core/constants/**`, and other features' `domain/`. Enforced by `test/architecture/domain_purity_test.dart`.  
> JSON mapping (compact keys) and SHA-256 hashing live in `data/` DTOs, never in entities.  
> All entities extend `Equatable`.

### 2.1 `market_data` Domain (`Owner: Antigravity`)

```dart
enum AssetClass { crypto, stock, forex }

enum Timeframe {
  m1('1m', '1m', 60),
  m5('5m', '5m', 300),
  m15('15m', '15m', 900),
  h1('1H', '1h', 3600),
  h4('4H', '4h', 14400),
  d1('1D', '1d', 86400),
  w1('1W', '1w', 604800);

  const Timeframe(this.label, this.binanceCode, this.seconds);
  final String label;
  final String binanceCode;
  final int seconds;
}

class MarketSymbol {
  final String symbol;       // Canonical: 'BTCUSDT', 'AAPL', 'EUR/USD' (equality key)
  final String displayName;  // 'BTC / USDT', 'Apple Inc.', 'EUR / USD'
  final AssetClass assetClass;
  final String exchange;     // 'BINANCE', 'NASDAQ', 'FOREX'
  const MarketSymbol({
    required this.symbol,
    required this.displayName,
    required this.assetClass,
    required this.exchange,
  });
}

class Candle {
  final int timeSec; // UTC Unix epoch seconds (matches swm_chart). Stocks/forex fetched with timezone=UTC.
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;
  final bool isClosed; // closed candles are NEVER dropped by UI throttling
  const Candle({
    required this.timeSec,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
    this.isClosed = true,
  });
}

class TickerTick {
  final String symbol;
  final double price;
  final double changePercent24h;
  final double high24h;
  final double low24h;
  final int timestampSec;
  final bool isStale; // true when served from stale L2 cache (stocks/forex)
  const TickerTick({
    required this.symbol,
    required this.price,
    required this.changePercent24h,
    required this.high24h,
    required this.low24h,
    required this.timestampSec,
    this.isStale = false,
  });
}

abstract interface class MarketDataRepository {
  Future<List<Candle>> getHistoricalCandles({
    required MarketSymbol symbol,
    required Timeframe timeframe,
    int limit = 300,
    bool forceRefresh = false,
  });

  /// Candles strictly after [afterTimeSec]; used for gap resync on app resume.
  Future<List<Candle>> getCandlesSince({
    required MarketSymbol symbol,
    required Timeframe timeframe,
    required int afterTimeSec,
  });

  Stream<Candle> watchKlineStream({
    required MarketSymbol symbol,
    required Timeframe timeframe,
  });

  Future<List<MarketSymbol>> searchSymbols(String query, {AssetClass? filter});
}

/// Single shared live-price source for Watchlist, Paper Trading, Alerts and the chart header.
/// Ref-counted: each consumer registers the symbols it needs; the hub subscribes the UNION.
/// Crypto -> 1 multiplexed Binance WS (SUBSCRIBE/UNSUBSCRIBE control frames, no reconnect on change).
/// Stocks/Forex -> market-proxy `type=quote` polling every QuotaLimits.stocksForexPollSec.
/// Emits a merged Map (latest tick per symbol) throttled to QuotaLimits.wsUiThrottleMs.
abstract interface class LivePriceHub {
  /// Returns a lease; call [LivePriceLease.release] (e.g. in ref.onDispose) to unsubscribe.
  LivePriceLease acquire(String consumerId, Set<MarketSymbol> symbols);

  /// Latest tick per subscribed symbol (merged with scan BEFORE throttling).
  Stream<Map<String, TickerTick>> watchPrices();

  /// Last known price, or null if never received.
  TickerTick? latest(String symbolCode);

  /// Lifecycle hooks (driven by AppLifecycleListener in presentation).
  void onBackgrounded(); // disconnect after wsBackgroundGraceSec
  void onResumed();      // reconnect + emit resync signal
}

abstract interface class LivePriceLease {
  void update(Set<MarketSymbol> symbols);
  void release();
}
```

### 2.2 `chart` Domain (`Owner: Antigravity`)

```dart
enum ChartSeriesType { candlestick, line, area }

enum DrawingToolType {
  none('none'),
  horizontalLine('hl'),
  trendline('tl'),
  fibonacci('fib');

  const DrawingToolType(this.code);
  final String code;
  static DrawingToolType fromCode(String c) =>
      values.firstWhere((e) => e.code == c, orElse: () => none);
}

class DrawingPoint {
  final int timeSec;
  final double price;
  const DrawingPoint(this.timeSec, this.price);
}

class DrawingObject {
  final String id;                 // UUID v4 (client-generated); merge key
  final DrawingToolType type;
  final List<DrawingPoint> points; // hl: 1 pt, tl/fib: 2 pts
  final String colorHex;           // e.g. '#2962FF'
  final double lineWidth;
  const DrawingObject({
    required this.id,
    required this.type,
    required this.points,
    this.colorHex = '#2962FF',
    this.lineWidth = 1.5,
  });
}

enum IndicatorType { ema, sma, bollingerBands, rsi, volume }

class IndicatorConfig {
  final String id;
  final IndicatorType type;
  final int period;
  final double stdDev;
  final String colorHex;
  final bool visible;
  const IndicatorConfig({
    required this.id,
    required this.type,
    required this.period,
    this.stdDev = 2.0,
    this.colorHex = '#FF9800',
    this.visible = true,
  });
}

class ChartWorkspace {
  final String symbol;
  final AssetClass assetClass;
  final Timeframe timeframe;
  final ChartSeriesType chartType;
  final List<DrawingObject> drawings;
  final List<IndicatorConfig> indicators;
  final String payloadHash;    // canonical hash, see §3.1
  final int version;           // server version last seen (optimistic lock)
  final bool isDirty;          // local changes not yet synced (persisted in Hive)
  final DateTime updatedAt;
  const ChartWorkspace({
    required this.symbol,
    required this.assetClass,
    required this.timeframe,
    required this.chartType,
    required this.drawings,
    required this.indicators,
    required this.payloadHash,
    this.version = 0,
    this.isDirty = false,
    required this.updatedAt,
  });
}

abstract interface class WorkspaceRepository {
  Future<ChartWorkspace> loadWorkspace(MarketSymbol symbol);

  /// Hive write, sets isDirty = true. Never touches network.
  Future<void> saveLocalImmediate(ChartWorkspace workspace);

  /// Calls `save_workspace` RPC if hash differs from lastSyncedHash.
  /// On VersionConflictFailure: fetches remote, merges (§3.2), retries once.
  Future<ChartWorkspace> syncToCloudIfChanged(ChartWorkspace workspace);

  /// On app start / sign-in: sync every workspace with isDirty == true.
  Future<void> syncDirtyWorkspaces();

  /// Guest -> Cloud migration (§3.2 rules). Returns symbols whose guest copy was kept in backup.
  Future<List<String>> migrateGuestToCloud();
}
```

### 2.3 `auth`, `watchlist`, `alerts`, `paper_trading` Domains (`Owner: Claude`)

```dart
// auth
class AuthUser {
  final String id;
  final String? email;
  final String? displayName;
  final bool isGuest;
  const AuthUser({required this.id, this.email, this.displayName, required this.isGuest});
}

abstract interface class AuthRepository {
  Stream<AuthUser> watchAuthState();
  AuthUser get currentUser;
  Future<AuthUser> signInWithEmail(String email, String password);
  Future<AuthUser> signUpWithEmail(String email, String password, {String? displayName});
  /// Web: full-page PKCE redirect; migration runs after session restore, NOT here.
  Future<void> signInWithGoogle();
  /// Wipes ALL user-scoped Hive boxes (never relabels them as guest data).
  Future<void> signOut();
}

/// Orchestrates one-time Guest -> Cloud migration after a session is established.
/// Idempotent: guarded by Hive key `migratedForUserId`.
abstract interface class GuestMigrationService {
  Future<GuestMigrationReport> migrateIfNeeded(AuthUser user);
}

class GuestMigrationReport {
  final List<String> droppedWatchlistSymbols; // truncated beyond 30
  final List<String> workspacesKeptInBackup;  // merged size > 256 KB
  final bool guestPaperDataArchived;          // guest paper data is NEVER migrated
  const GuestMigrationReport({
    this.droppedWatchlistSymbols = const [],
    this.workspacesKeptInBackup = const [],
    this.guestPaperDataArchived = false,
  });
}

// watchlist
class WatchlistItem {
  final MarketSymbol symbol;
  final int sortOrder;
  const WatchlistItem({required this.symbol, required this.sortOrder});
}

abstract interface class WatchlistRepository {
  Future<List<WatchlistItem>> getWatchlist();
  Future<void> addSymbol(MarketSymbol symbol); // Throws QuotaExceededFailure if >= 30
  Future<void> removeSymbol(String symbolCode);
  Future<void> reorder(List<String> orderedSymbols);
  /// Calls `merge_guest_watchlist` RPC. Returns dropped symbols.
  Future<List<String>> migrateGuestToCloud();
}

// alerts
enum AlertCondition { crossingUp, crossingDown, gte, lte }

class PriceAlert {
  final String id;
  final String symbol;
  final AssetClass assetClass;
  final AlertCondition condition;
  final double targetPrice;
  final String note;
  final bool isActive;
  final DateTime? triggeredAt;
  final DateTime createdAt;
  const PriceAlert({
    required this.id,
    required this.symbol,
    required this.assetClass,
    required this.condition,
    required this.targetPrice,
    this.note = '',
    this.isActive = true,
    this.triggeredAt,
    required this.createdAt,
  });
}

abstract interface class AlertRepository {
  Future<List<PriceAlert>> getAlerts({bool activeOnly = false});
  Future<PriceAlert> createAlert(PriceAlert alert); // Throws QuotaExceededFailure if >= 20 active
  /// Idempotent: returns false if already triggered elsewhere (other tab/device).
  Future<bool> markTriggered(String alertId);
  Future<void> deleteAlert(String alertId);
}

/// Pure function. Alerts are evaluated client-side ONLY while the app is open (MVP).
/// crossingUp/crossingDown require prevPrice; prevPrice == null (first tick) never fires a crossing.
abstract final class AlertEvaluator {
  static bool shouldFire(PriceAlert alert, double? prevPrice, double price) => switch (alert.condition) {
        AlertCondition.gte => price >= alert.targetPrice,
        AlertCondition.lte => price <= alert.targetPrice,
        AlertCondition.crossingUp => prevPrice != null && prevPrice < alert.targetPrice && price >= alert.targetPrice,
        AlertCondition.crossingDown => prevPrice != null && prevPrice > alert.targetPrice && price <= alert.targetPrice,
      };
}

// paper_trading
enum OrderSide { buy, sell }

class VirtualPortfolio {
  final double cashBalance;
  final double initialBalance;
  final DateTime updatedAt;
  const VirtualPortfolio({
    required this.cashBalance,
    this.initialBalance = 10000.00,
    required this.updatedAt,
  });
}

class PaperPosition {
  final String symbol;
  final AssetClass assetClass;
  final double quantity;
  final double avgEntryPrice;
  const PaperPosition({
    required this.symbol,
    required this.assetClass,
    required this.quantity,
    required this.avgEntryPrice,
  });
}

class PaperOrder {
  final String id;
  final String symbol;
  final AssetClass assetClass;
  final OrderSide side;
  final double quantity;
  final double executionPrice;
  final double notionalValue;
  final DateTime createdAt;
  const PaperOrder({
    required this.id,
    required this.symbol,
    required this.assetClass,
    required this.side,
    required this.quantity,
    required this.executionPrice,
    required this.notionalValue,
    required this.createdAt,
  });
}

abstract interface class PaperTradingRepository {
  Future<VirtualPortfolio> getPortfolio();
  Future<List<PaperPosition>> getPositions();
  Future<List<PaperOrder>> getOrderHistory({int limit = 50});
  /// executionPrice comes from LivePriceHub.latest(); server rejects <= 0 / non-finite.
  Future<PaperOrder> executeMarketOrder({
    required MarketSymbol symbol,
    required OrderSide side,
    required double quantity,
    required double executionPrice,
  });
  Future<void> resetVirtualAccount(); // calls reset_virtual_portfolio() RPC
}

/// Pure Dart mirror of execute_paper_order math, used by Guest Mode (Hive) so guest and cloud behave identically.
abstract final class PaperMath {
  static double roundQty(double q) => double.parse(q.toStringAsFixed(8));
  /// Sell of >= position - epsilon closes the whole position (no dust rows).
  static bool isFullClose(double sellQty, double positionQty) =>
      sellQty >= positionQty - 0.00000001;
  /// Weighted average on buy; unchanged on partial sell.
  static double newAvgEntry(double oldQty, double oldAvg, double buyQty, double buyPrice) =>
      (oldQty * oldAvg + buyQty * buyPrice) / (oldQty + buyQty);
}
```

---

## 3. Compact JSONB Schema (`chart_workspaces`)

To keep PostgreSQL rows tiny (`< 15 KB` typical, hard cap `262,144 bytes` for `drawings` and for `indicators`), they use compact keys:

```json
{
  "drawings": [
    {"id": "d_01", "t": "hl", "p": [[1732800000, 95400.5]], "c": "#2962FF", "w": 1.5},
    {"id": "d_02", "t": "tl", "p": [[1732700000, 92000.0], [1732850000, 96100.0]], "c": "#26A69A", "w": 1.5},
    {"id": "d_03", "t": "fib", "p": [[1732600000, 89000.0], [1732850000, 97500.0]], "c": "#FF9800", "w": 1.0}
  ],
  "indicators": [
    {"id": "ema_20", "type": "ema", "period": 20, "sd": 2.0, "c": "#FF9800", "v": true},
    {"id": "bb_20", "type": "bollingerBands", "period": 20, "sd": 2.0, "c": "#2962FF", "v": true},
    {"id": "rsi_14", "type": "rsi", "period": 14, "sd": 2.0, "c": "#AB47BC", "v": true}
  ]
}
```

### 3.1 Canonical `payload_hash` (cross-platform deterministic)

`jsonEncode` renders doubles differently on Web (`1.0` → `1`) and the Dart VM (`1.0` → `1.0`), so the hash MUST NOT use raw `jsonEncode` output. Spec:

1. Build the canonical string by hand (`CanonicalJson.encode` in `chart/data/`), with keys in this fixed order:  
   root `tf`, `ct`, `d`, `i` · drawing `id`, `t`, `p`, `c`, `w` · indicator `id`, `type`, `period`, `sd`, `c`, `v`.
2. Drawings and indicators sorted by `id` ascending before encoding.
3. Every number is written with `num.toStringAsFixed(8)`, then trailing zeros and a trailing `.` are trimmed (`95400.50000000` → `95400.5`, `2.00000000` → `2`). Integers (`timeSec`, `period`) use the same path.
4. Strings are JSON-escaped; colors upper-cased (`#2962FF`); no whitespace.
5. `payload_hash` = lowercase hex SHA-256 of the UTF-8 bytes.
6. Golden test `test/features/chart/canonical_hash_test.dart` runs on VM **and** `--platform chrome` and asserts the same hash.

### 3.2 Conflict & Guest Merge Rules

- **Cloud save** goes through `save_workspace` RPC (§3.3) with `p_expected_version`. On `VERSION_CONFLICT`: fetch remote → union drawings by `id` (local wins on same `id`) and indicators by `id` → retry once. Accepted MVP risk: a drawing deleted on another device may reappear (no tombstones yet).
- **Guest → Cloud workspaces:** no cloud row → upload guest. Both exist → union by `id`, keep cloud `tf`/`ct`; if merged size > 256 KB keep cloud and store guest copy in Hive box `guest_backup`.
- **Guest → Cloud watchlist:** cloud items (cloud order) then non-duplicate guest items (guest order), truncated at 30, server-side in one RPC.
- **Guest → Cloud paper trading:** never migrated. Cloud portfolio wins; guest data archived read-only in Hive.

### 3.3 Postgres RPC & Trigger Contracts (`0001_initial_schema.sql`, Owner: Antigravity)

All RPCs: `SECURITY DEFINER`, `SET search_path = ''` (fully qualified names), user derived from `auth.uid()` (never a `p_user_id` param), `REVOKE EXECUTE ... FROM PUBLIC, anon; GRANT EXECUTE ... TO authenticated`. Errors raised as `P0001` with the message codes in §1.1.

| Function | Signature | Behavior |
| :--- | :--- | :--- |
| `execute_paper_order` | `(p_symbol text, p_asset_class text, p_side text, p_quantity numeric, p_price numeric) returns public.paper_orders` | `p_quantity := round(p_quantity, 8)`; rejects `p_price <= 0` / NaN (`INVALID_PRICE`), `p_quantity <= 0` (`INVALID_QUANTITY`); `SELECT ... FOR UPDATE` on portfolio + position; buy → weighted avg; sell with `p_quantity >= qty - 0.00000001` → full close (row deleted); `INSUFFICIENT_FUNDS` / `INSUFFICIENT_POSITION`. Client price accepted in MVP (accepted risk, no leaderboard). |
| `reset_virtual_portfolio` | `() returns public.virtual_portfolios` | Deletes own positions & orders, cash back to `10000`. |
| `save_workspace` | `(p_symbol text, p_asset_class text, p_payload jsonb, p_hash text, p_expected_version int) returns int` | Insert if `p_expected_version = 0` and no row; else `UPDATE ... WHERE version = p_expected_version`; 0 rows → `VERSION_CONFLICT`. Returns new version. |
| `merge_guest_watchlist` | `(p_symbols jsonb) returns text[]` | Applies §3.2 watchlist rule atomically; returns dropped symbols. |
| `mark_alert_triggered` | `(p_alert_id uuid) returns boolean` | `UPDATE ... SET is_active = false, triggered_at = now() WHERE id = p_alert_id AND user_id = auth.uid() AND is_active RETURNING` → `true` only for the first caller. |

| Trigger / Constraint | Rule |
| :--- | :--- |
| `trg_watchlist_limit` | > 30 rows per user → `P0001 QUOTA_WATCHLIST` |
| `trg_alert_limit` | > 20 active alerts per user → `P0001 QUOTA_ALERTS` |
| `chart_workspaces` | `CHECK (pg_column_size(drawings) <= 262144)`, `CHECK (pg_column_size(indicators) <= 262144)` |
| `virtual_portfolios` | `cash_balance NUMERIC(24,8) CHECK (cash_balance >= 0)` |
| `paper_positions` | `quantity NUMERIC(20,8) CHECK (quantity >= 0)`, `avg_entry_price NUMERIC(24,8)` |
| `paper_orders` | `quantity NUMERIC(20,8)`, `execution_price NUMERIC(24,8)`, `notional_value NUMERIC(24,8)` |
| Paper tables RLS | `SELECT` own rows only; **no** client `INSERT/UPDATE/DELETE` policies |
| `market_data_cache` | PK `(type, symbol, interval)`; RLS deny all; `service_role` only; `refreshing_until timestamptz` lease column |
| `supported_symbols` | Allowlist for `market-proxy` (stocks/forex); public `SELECT`, no client writes |

---

## 4. Supabase Edge Function Contract (`market-proxy`)

### Endpoint
`GET /functions/v1/market-proxy` — `verify_jwt = true` (anon JWT accepted for guests).

### Query Parameters
| Param | Required | Allowed Values | Default |
| :--- | :--- | :--- | :--- |
| `type` | Yes | `klines`, `quote` | `klines` |
| `symbol` | Yes | `^[A-Z0-9./:-]{1,20}$` **AND** present in `supported_symbols` | - |
| `interval` | For `klines` | `1m`, `5m`, `15m`, `1H`, `4H`, `1D`, `1W` | `1D` |
| `limit` | Optional | `10..500` | `200` |
| `after` | Optional (`klines`) | Unix sec; candles strictly after (gap resync) | - |

`provider` param removed: provider selection is internal. Symbol mapping (`EUR/USD` ↔ provider formats) lives only in `providers/*.ts`. Twelve Data calls always pass `timezone=UTC`.

### Provider Routing
- `quote`: Finnhub first → Twelve Data on `429`/`5xx`/unknown symbol → stale L2.
- `klines`: Twelve Data → **stale L2** on `429`/`5xx`/daily-credit exhaustion. *(Finnhub candles are premium-only [VERIFY]; not used for klines.)*

### Response Headers
- `X-Cache`: `HIT-L1` | `HIT-L2` | `MISS` | `STALE`
- `X-Provider`: `twelvedata` | `finnhub` | `cache`
- `Cache-Control`: `public, max-age=60` (quote/intraday) or `public, max-age=3600` (`1D`/`1W`)
- CORS `Access-Control-Allow-Origin`: app origin(s) from env `ALLOWED_ORIGINS`

### Response Body (`type=klines`)
```json
{
  "symbol": "AAPL",
  "interval": "1D",
  "provider": "twelvedata",
  "stale": false,
  "candles": [
    {"time": 1732665600, "open": 234.1, "high": 236.5, "low": 233.0, "close": 235.8, "volume": 41200500}
  ]
}
```

### Response Body (`type=quote`)
```json
{
  "symbol": "AAPL",
  "provider": "finnhub",
  "stale": false,
  "price": 235.80,
  "changePercent": 0.94,
  "high": 236.50,
  "low": 233.00,
  "timestamp": 1732741200
}
```

### Error Codes
- `400`: Invalid or unsupported symbol / query parameters (`{"error": "..."}`)
- `401`: Missing/invalid JWT
- `429`: All providers rate-limited AND no L2 data at all (`{"error": "Upstream rate limit exceeded", "retryAfterSec": 60}`)
- `502`: Upstream error with no cached fallback / unconfigured API keys

---

## 5. Public Cross-Feature Riverpod Providers Contract

**Riverpod:** `flutter_riverpod: ^3.3.2`, no codegen, no `flutter_riverpod/legacy.dart` imports. Root: `ProviderScope(retry: (_, __) => null)` — retries live only in the data layer.

| Provider Name | Type | Owner | File | Consumers |
| :--- | :--- | :--- | :--- | :--- |
| `authStateProvider` | `StreamProvider<AuthUser>` | Claude | `auth/presentation/providers/auth_providers.dart` | All features (Guest vs Cloud) |
| `activeSymbolProvider` | `NotifierProvider<ActiveSymbolNotifier, MarketSymbol>` | Antigravity | `chart/presentation/controllers/active_symbol_controller.dart` | Chart, Watchlist, Paper Trading, Alerts |
| `activeTimeframeProvider` | `NotifierProvider<TimeframeNotifier, Timeframe>` | Antigravity | `chart/presentation/controllers/timeframe_controller.dart` | Chart, Market Data |
| `livePriceHubProvider` | `Provider<LivePriceHub>` | Antigravity | `market_data/presentation/providers/live_price_providers.dart` | Internal + feature providers below |
| `livePricesProvider` | `StreamProvider.family<Map<String, TickerTick>, LivePriceRequest>` | Antigravity | same file | Watchlist UI, Paper Trading PnL, Alerts Evaluator, Chart header |
| `activeDrawingToolProvider` | `NotifierProvider<DrawingToolNotifier, DrawingToolType>` | Claude | `chart/presentation/widgets/drawing_tool_provider.dart` | `SwmChartCanvas`, `DrawingToolbar` |
| `activeWorkspaceProvider` | `AsyncNotifierProvider<WorkspaceSyncController, ChartWorkspace>` | Antigravity | `chart/presentation/controllers/workspace_sync_controller.dart` | `SwmChartCanvas`, `IndicatorModal`, `DrawingToolbar` |

`LivePriceRequest` = `(String consumerId, Set<MarketSymbol> symbols)` with value equality (`Equatable`, set compared order-independently). The family acquires a lease on build and releases it in `ref.onDispose`. Each feature subscribes to its own set:

- Watchlist → watchlist symbols
- Paper Trading → open positions + symbol in order ticket
- Alerts → symbols with active alerts
- Chart header → active symbol

`watchlistLiveTickersProvider` (v1) is **removed**; use `livePricesProvider` with `consumerId: 'watchlist'`.
