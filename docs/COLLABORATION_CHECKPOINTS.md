# Xparks — 2-Agent Collaboration & Mutual Peer Advisory Checkpoints (Antigravity x Claude)

> **Project:** Xparks (`xparks` / `com.xparks.app`)  
> **SDK:** FVM Flutter `3.41.9` (Dart `3.11.5`)  
> **Workflow Rule:** No code scaffolding starts until **Claude completes Gate Pre-0 Peer Advisory** in `docs/ADVISORY_REVIEW.md` and the User approves CP-0. Subsequent gates use **Mutual Peer Advisory** (each agent audits the other's work).

---

## 1. 2-Agent Role, Peer Advisory & Exclusive File Ownership Matrix (Zero Merge Conflicts)

| Agent | Build Role | Peer Advisory & Audit Role | Exclusive File Ownership | Forbidden Edits Without Change Request |
| :--- | :--- | :--- | :--- | :--- |
| **Antigravity** | Principal Architect & Core Engine Lead | Audits Claude's `auth`, `watchlist`, `paper_trading`, `alerts`, and widget tests at **Gates 1, 2, & 3** | `pubspec.yaml`, `.fvmrc`, `lib/main.dart`, `lib/app.dart`, `lib/core/**`, `supabase/**`, `lib/features/market_data/**`, `lib/features/chart/domain/**`, `lib/features/chart/data/**`, `lib/features/chart/presentation/controllers/**`, `lib/features/chart/presentation/screens/chart_screen.dart`, `lib/features/chart/presentation/widgets/swm_chart_canvas.dart`, `lib/features/chart/presentation/widgets/ohlcv_header_bar.dart`, `test/features/market_data/**`, `test/features/chart/indicator_calculator_test.dart`, `test/features/chart/workspace_sync_test.dart` | `lib/features/auth/**`, `lib/features/watchlist/**`, `lib/features/alerts/**`, `lib/features/paper_trading/**`, `drawing_toolbar.dart`, `indicator_modal.dart` |
| **Claude** | Feature Builder & UX Lead | **Gate Pre-0 Advisor** on `ARCHITECTURE.md` & `API_CONTRACTS.md`; audits Antigravity's SQL/RLS, Edge Function, `market_data`, & `chart` sync at **Gates 1, 2, & 3** | `lib/features/auth/**`, `lib/features/watchlist/**`, `lib/features/paper_trading/**`, `lib/features/alerts/**`, `lib/features/chart/presentation/widgets/drawing_toolbar.dart`, `lib/features/chart/presentation/widgets/drawing_tool_provider.dart`, `lib/features/chart/presentation/widgets/indicator_modal.dart`, `test/features/auth/**`, `test/features/watchlist/**`, `test/features/paper_trading/**`, `test/features/alerts/**` | `supabase/**`, `lib/core/**` (after CP-0), `lib/features/*/domain/**` (after CP-0), `swm_chart_canvas.dart`, `market_data/**` |

---

## 2. Checkpoint Pipeline (With Mutual Peer Advisory Gates)

```mermaid
flowchart LR
    Pre0["Gate Pre-0 [Claude Peer Advisor]\nArchitecture, RLS, Dual-API\n& Dependency Advisory"] --> CP0["CP-0 [Antigravity]\nFVM 3.41.9 + Flutter Create\n+ Locked Domain & Core"]
    CP0 --> CP1A["CP-1A [Antigravity]\nSQL + Edge Cache +\nBinance WS + Hive"]
    CP0 --> CP1B["CP-1B [Claude]\nAuth + Guest Mode +\nWatchlist 30-Limit"]
    CP1A --> G1["Gate 1 [Mutual Peer Audit]\nClaude audits SQL/Edge/WS;\nAgy audits Auth/Watchlist"]
    CP1B --> G1
    G1 --> CP2A["CP-2A [Antigravity]\nswm_chart 60fps + Indicators\n+ 2s Debounced JSONB Sync"]
    G1 --> CP2B["CP-2B [Claude]\nPaper Trading $10k +\nAlerts + Toolbars UX"]
    CP2A --> G2["Gate 2 [Mutual Peer Audit]\nClean Arch Import Check +\nConcurrency & Edge Cases"]
    CP2B --> G2
    G2 --> CP3["CP-3 [Agy + Claude]\nFull Multi-Pane Integration\nWeb + Android APK Build"]
    CP3 --> G3["Gate 3 & CP-4 [Joint Audit]\nRelease, Quota & Final Tests"]
```

---

## 3. Master Checkpoint Board

| Gate / CP | Owner | Branch | Status | Definition of Done (DoD) | Verification Command |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Gate Pre-0** | **Claude** *(Peer Advisor)* | `main` | **DONE — APPROVED_WITH_CHANGES** (amendments applied in contracts `v2`) | Claude reviews `ARCHITECTURE.md`, `API_CONTRACTS.md`, and signs off all 8 advisory items in `docs/ADVISORY_REVIEW.md`. | Manual review sign-off in `docs/ADVISORY_REVIEW.md` |
| **CP-0** | **Antigravity** | `dev` | **DONE** | Git repo initialized + `dev` branch created. `.fvmrc` pinned to `3.41.9`, `flutter create --org com.xparks --project-name xparks` (`com.xparks.app`), `pubspec.yaml` resolved (`flutter_riverpod 3.3.2`, `swm_chart 0.20.0`, `go_router 17.5.0`, `supabase_flutter 2.18.3`, `hive_ce_flutter 2.3.4`), `lib/core/**` & all `domain/` contracts `v2` locked, `domain_purity_test.dart` + `canonical_hash_test.dart` + domain unit tests green, `[VERIFY]` items resolved. | `fvm flutter pub get && fvm flutter analyze && fvm flutter test` (13/13 passed) |
| **CP-1A** | **Antigravity** | `feat/agy-backend-market` | **DONE** (pushed `71da046` to `dev` & `main`; Gate 1 **APPROVED_WITH_CHANGES**, R1–R3 due in CP-2A first commit) | `0001_initial_schema.sql` (all RPCs/triggers in `API_CONTRACTS.md` §3.3, `supported_symbols`) + `market-proxy` (allowlist, Finnhub/TD quote failover, TD klines → stale L2, L1/L2 cache + refresh lease); `LivePriceHub` (Binance multiplexed WS with SUBSCRIBE/UNSUBSCRIBE, scan-then-throttle, stocks/forex polling) + `livePricesProvider`; Hive LRU cache + CP-1B Change Requests #1–#5 resolved. | `fvm flutter analyze && fvm flutter test` (81/81 passed) |
| **CP-1B** | **Claude** | `feat/claude-auth-watchlist` | **DONE** (PR #1 merged, `1e9416f`; Gate 1 Agy audit **APPROVED**) | Email/Pass + Google OAuth (PKCE, migration after redirect) + Guest Mode + `GuestMigrationService` (idempotent, `merge_guest_watchlist`), sign-out wipes user-scoped Hive; Watchlist max 30 enforced, wired to `livePricesProvider`. | `fvm flutter test test/features/auth/ test/features/watchlist/` |
| **Gate 1** | **Mutual** *(Claude ↔ Agy)* | `dev` | **DONE** (Agy → CP-1B **APPROVED**; Claude → CP-1A **APPROVED_WITH_CHANGES**, see `HANDOFF_LOG.md` #009) | Claude audits SQL RLS, RPC hardening (`auth.uid()`, `search_path = ''`, anon revoked, numeric types), Edge allowlist + stale fallback, `LivePriceHub` throttling; Antigravity audits Guest->Cloud merge, sign-out wipe & Auth PKCE. pgTAP smoke tests green. | Mutual audit sign-off in `HANDOFF_LOG.md` + `supabase/tests/rls_and_rpcs_smoke.sql` |
| **CP-2A** | **Antigravity** | `feat/agy-chart-engine` | **DONE** (`65da3c6` pushed; Gate 1 R1–R3 & #4–#5 verified; Gate 2 **APPROVED_WITH_CHANGES**, G1–G3 due in CP-3 first commit) | `swm_chart` Candlestick/Line/Area + EMA/SMA/BB/RSI/Vol; 2s debounced sync via `save_workspace` RPC (version check, union-by-id conflict merge, persistent `isDirty` + `syncDirtyWorkspaces`), canonical cross-platform hash; responsive `ChartScreen` shell. | `fvm flutter analyze && fvm flutter test` (88/88 passed) |
| **CP-2B** | **Claude** | `feat/claude-trade-alerts` | **DONE** (on `dev` & `main` `60fe87c`; Gate 2 Agy audit **APPROVED**) | Paper Trading `$10,000` (RPC + Guest Hive fallback via `PaperMath`), live PnL from `livePricesProvider`, Price Alerts (`AlertEvaluator`, idempotent trigger, 20-limit) + in-app banner, Drawing Toolbar & Indicator Modal. | `fvm flutter test test/features/paper_trading/ test/features/alerts/` |
| **Gate 2** | **Mutual** *(Claude ↔ Agy)* | `feat/agy-cp3-integration` | **DONE** (Claude → CP-2A **APPROVED_WITH_CHANGES** #011; Agy → CP-2B **APPROVED** #012; G1–G3 fixed) | `domain_purity_test` green, WS throttling (closed klines never dropped) & lifecycle grace/resync check, optimistic lock & conflict merge review. | `fvm flutter analyze && fvm flutter test` + Audit sign-off |
| **CP-3** | **Agy + Claude** | `feat/agy-cp3-integration` | **DONE** (pushed `0447f4c` to `dev` & `main`; `136/136` tests, Web & Android APK debug builds green; Gate 3 found 1 required layout fix, R4) | All panels wired inside `ChartScreen` (Web 3-pane & Android tabs). Web & Android debug builds succeed cleanly. | `fvm flutter build web && fvm flutter build apk --debug` |
| **Gate 3 & CP-4** | **Agy + Claude** | `main` | **IN PROGRESS** — Gate 3 (Claude): **APPROVED_WITH_CHANGES** (R4 tablet Trade panel). CP-4: code, local and runtime checks done; live-Supabase checks #3–#4, #6–#10 and #13 in `docs/WALKTHROUGH.md` §3 are blocked until a Supabase project exists (User) | Full test suite green, zero Supabase egress for crypto verified in DevTools, `X-Cache: HIT-L1/L2` verified, walkthrough written. | `fvm flutter analyze && fvm flutter test` |

---

## 4. Change-Control Protocol (After CP-0 Lock)

1. Never edit another agent's exclusive files directly.
2. If Claude needs a new field in a `domain/` entity or a new `core/` helper:
   - Log a `CHANGE REQUEST` in `docs/HANDOFF_LOG.md` referencing `docs/API_CONTRACTS.md`.
   - Antigravity reviews & updates the contract on `dev`, then Claude pulls cleanly.
3. Every completed task or peer audit MUST append an entry in `docs/HANDOFF_LOG.md` with:
   - Timestamp, Agent, Checkpoint, Files touched, Test command & output, Next action for partner.

## 5. Branch & Merge Policy (User directive, 2026-11-29)

1. Feature branches start from the latest `dev`.
2. A finished feature lands on **both `dev` and `main`**. After a PR merges into either branch, fast-forward the other one to the same commit, so `dev` and `main` always point to the same commit until a separate release flow is introduced.
3. Before starting a checkpoint, `git fetch` and confirm `origin/dev == origin/main`. If they differ, sync them first (fast-forward only, never force-push) and log it in `HANDOFF_LOG.md`.
4. **Push by Claude (User directive):** Antigravity runs in a non-interactive shell where `git push` blocks on the credential prompt. When Antigravity has committed or merged locally and cannot push, Claude pushes those branches to `origin` at the start of the next handoff. Claude first checks that each branch fast-forwards from `origin`, that the working tree is clean, and that no secret files (`.env*`, `env/*.json`) are included. Claude never force-pushes, and records the pushed commit in `HANDOFF_LOG.md`.
