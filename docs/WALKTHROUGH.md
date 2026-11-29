# Xparks — Run, Deploy & Release Verification Walkthrough

> Written at Gate 3 / CP-4 (`HANDOFF_LOG.md` Entry #014). Commands assume Windows PowerShell in the repo root.
> Flutter is always invoked through FVM (`3.41.9`).

## 1. Run locally in Guest Mode (no Supabase)

Without `env/dev.json`, the app runs fully in Guest Mode:

- Crypto charts, watchlist, paper trading and alerts work from Binance plus Hive.
- Stocks and forex need Supabase (`market-proxy`) and stay empty.

```powershell
fvm flutter pub get
fvm flutter run -d chrome
```

## 2. Create the Supabase project (free tier)

1. Create a project at supabase.com and note its **project ref**, **URL** and **anon key**.
2. Copy `env/dev.example.json` to `env/dev.json` and fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY`. `env/*.json` is git-ignored; never commit it.
3. Install the Supabase CLI (and Deno for the type check), then:

```powershell
supabase login
supabase link --project-ref <project-ref>
supabase db push                       # applies supabase/migrations/0001_initial_schema.sql
supabase secrets set FINNHUB_API_KEY=<key> TWELVE_DATA_API_KEY=<key> ALLOWED_ORIGINS=http://localhost:5173,https://<your-domain>
deno check supabase/functions/market-proxy/index.ts
supabase functions deploy market-proxy
```

4. In **Authentication**:
   - Enable Email and Google.
   - Add these redirect URLs:
     - your web origin(s)
     - `com.xparks.app://login-callback` (Android)
5. Run with the cloud config:

```powershell
fvm flutter run -d chrome --web-port 5173 --dart-define-from-file=env/dev.json
```

## 3. CP-4 release verification checklist

Run these once a Supabase project exists. Record the results in `HANDOFF_LOG.md`.

| # | Check | How | Expected |
| :-- | :--- | :--- | :--- |
| 1 | Static analysis & tests | `fvm flutter analyze; fvm flutter test` | `No issues found!`; all tests pass |
| 2 | Builds | `fvm flutter build web`; `fvm flutter build apk --debug` | Both build |
| 3 | SQL smoke test | `psql "<db-connection-string>" -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_rpcs_smoke.sql` | Ends in `ROLLBACK` with no exception |
| 4 | Edge type check | `deno check supabase/functions/market-proxy/index.ts` | No errors |
| 5 | Zero Supabase egress for crypto | Chrome DevTools → Network on a crypto chart | Only `data-api.binance.vision` (REST) and `data-stream.binance.vision` (WS); no `*.supabase.co` requests for crypto |
| 6 | Edge cache layers | Load `AAPL` 1D twice, then from a second browser | Response headers `X-Cache: MISS`, then `HIT-L1` or `HIT-L2` |
| 7 | Allowlist & errors | `GET …/functions/v1/market-proxy?type=quote&symbol=ZZZZ` | `400 Unsupported symbol`; no API key anywhere in any 502 body |
| 8 | Auth round trip | Email sign-up/sign-in, Google sign-in (web and Android) | Session restored after redirect; guest watchlist merged (≤ 30), guest paper trades archived |
| 9 | Sign-out isolation | Sign out, sign in as another user on the same device | No data from the previous user visible |
| 10 | Quotas | Add a 31st watchlist symbol; create a 21st active alert | Quota messages; DB triggers agree |
| 11 | Paper trading | Buy/sell fractional BTC, close in full, reset | No dust position; cash matches |
| 12 | Alerts | Create a crossing alert near the live price | One banner + sound, marked triggered once across two tabs |
| 13 | Quota budget | Supabase dashboard → Usage after a day of use | Within the `ARCHITECTURE.md` §4 estimates (DB < 80 MB, egress < 300 MB/mo, Edge < 150k/mo) |

## 4. Known limitations (MVP, by design)

- **Alerts** fire only while the app is open.
- **Paper trading** accepts the client's price (no leaderboard).
- **Supabase free projects** pause after about 7 days of low activity.
- **Twelve Data's free plan** has terms that restrict display to third parties. Review them before a public launch (`ARCHITECTURE.md` §9).
