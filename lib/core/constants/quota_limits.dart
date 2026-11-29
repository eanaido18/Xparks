/// Locked free-tier quota and throttling constants (API_CONTRACTS.md §1).
abstract final class QuotaLimits {
  static const int maxWatchlistFreeTier = 30;
  static const int maxActiveAlertsFreeTier = 20;
  static const int workspaceSaveDebounceMs = 2000;
  static const int wsUiThrottleMs = 100; // 10 FPS max UI update rate
  static const int maxWorkspaceJsonBytes = 262144; // 256 KB
  static const int candleCacheTtlIntradaySec = 60;
  static const int candleCacheTtlDailySec = 3600;
  static const int hiveCandleCacheMaxEntries = 50; // LRU cap
  static const double initialVirtualBalanceUsd = 10000.00;

  static const int stocksForexPollSec = 60;
  static const int wsBackgroundGraceSec = 30;
  static const int wsReconnectMinMs = 1000;
  static const int wsReconnectMaxMs = 30000;
  static const int wsStableResetSec = 60;
  static const int quantityScale = 8;
  static const double quantityEpsilon = 0.00000001;
}
