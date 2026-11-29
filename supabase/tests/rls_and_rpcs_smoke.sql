-- ============================================================================
-- Xparks Gate 1 SQL Smoke Test (RLS, Triggers, Hardened RPCs, Concurrency/Dust)
-- Run inside local `supabase start` / PostgreSQL:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_rpcs_smoke.sql
-- ============================================================================

BEGIN;

DO $$
DECLARE
  v_u1 UUID := '11111111-1111-1111-1111-111111111111';
  v_u2 UUID := '22222222-2222-2222-2222-222222222222';
  v_order public.paper_orders;
  v_port public.virtual_portfolios;
  v_ver INTEGER;
  v_dropped TEXT[];
  v_alert_id UUID;
  v_triggered BOOLEAN;
  v_pos_count INTEGER;
BEGIN
  -- 1. Create two auth users (triggers handle_new_user)
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (v_u1, 'user1@xparks.test', '{"display_name":"Trader One"}'::jsonb),
    (v_u2, 'user2@xparks.test', '{"display_name":"Trader Two"}'::jsonb);

  PERFORM 1 FROM public.virtual_portfolios WHERE user_id = v_u1 AND cash_balance = 10000;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Expected auto-provisioned $10,000 portfolio for user1';
  END IF;

  -- 2. Verify anon cannot execute hardened RPCs
  IF has_function_privilege('anon', 'public.execute_paper_order(text,text,text,numeric,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must NOT have EXECUTE on execute_paper_order';
  END IF;

  -- 3. Simulate authenticated user1
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', v_u1::text, true);

  -- 3a. Execute fractional crypto buy & dust-epsilon full close
  v_order := public.execute_paper_order('BTCUSDT', 'crypto', 'buy', 0.00012345, 90000);
  IF v_order.quantity <> 0.00012345 THEN
    RAISE EXCEPTION 'Unexpected buy quantity %', v_order.quantity;
  END IF;

  v_order := public.execute_paper_order('BTCUSDT', 'crypto', 'sell', 0.00012344, 91000);
  SELECT COUNT(*) INTO v_pos_count FROM public.paper_positions WHERE user_id = v_u1 AND symbol = 'BTCUSDT';
  IF v_pos_count <> 0 THEN
    RAISE EXCEPTION 'Expected full close to remove dust row';
  END IF;

  -- 3b. Verify INSUFFICIENT_FUNDS check
  BEGIN
    PERFORM public.execute_paper_order('BTCUSDT', 'crypto', 'buy', 1, 90000);
    RAISE EXCEPTION 'Expected INSUFFICIENT_FUNDS exception';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE 'INSUFFICIENT_FUNDS%' THEN RAISE; END IF;
  END;

  -- 3c. Reset virtual portfolio
  v_port := public.reset_virtual_portfolio();
  IF v_port.cash_balance <> 10000 THEN
    RAISE EXCEPTION 'Expected cash balance reset to 10000, got %', v_port.cash_balance;
  END IF;

  -- 3d. Watchlist 30-symbol merge & reorder at 30 rows
  SELECT public.merge_guest_watchlist(
    (SELECT jsonb_agg(jsonb_build_object(
      'symbol', 'SYM' || g,
      'display_name', 'Symbol ' || g,
      'asset_class', 'crypto',
      'exchange', 'BINANCE',
      'sort_order', g
    )) FROM generate_series(1, 32) AS g)
  ) INTO v_dropped;

  IF array_length(v_dropped, 1) <> 2 THEN
    RAISE EXCEPTION 'Expected 2 dropped symbols at 30 cap, got %', v_dropped;
  END IF;

  -- Plain UPDATE reorder at 30 rows must succeed (trigger fires on INSERT only)
  UPDATE public.watchlists SET sort_order = 99 WHERE user_id = v_u1 AND symbol = 'SYM1';

  -- 3e. Workspace optimistic locking
  v_ver := public.save_workspace('BTCUSDT', 'crypto', '{"tf":"1H","ct":"candlestick","d":[],"i":[]}'::jsonb, 'hash1', 0);
  IF v_ver <> 1 THEN RAISE EXCEPTION 'Expected version 1'; END IF;

  BEGIN
    PERFORM public.save_workspace('BTCUSDT', 'crypto', '{"tf":"4H","ct":"candlestick","d":[],"i":[]}'::jsonb, 'hash2', 0);
    RAISE EXCEPTION 'Expected VERSION_CONFLICT';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE 'VERSION_CONFLICT%' THEN RAISE; END IF;
  END;

  -- 3f. Alert idempotent mark_alert_triggered
  INSERT INTO public.price_alerts (user_id, symbol, asset_class, condition, target_price)
  VALUES (v_u1, 'BTCUSDT', 'crypto', 'gte', 100000)
  RETURNING id INTO v_alert_id;

  v_triggered := public.mark_alert_triggered(v_alert_id);
  IF v_triggered IS NOT TRUE THEN RAISE EXCEPTION 'First mark_alert_triggered must return true'; END IF;
  v_triggered := public.mark_alert_triggered(v_alert_id);
  IF v_triggered IS NOT FALSE THEN RAISE EXCEPTION 'Second mark_alert_triggered must return false'; END IF;

  -- 4. RLS isolation: user2 sees 0 rows of user1
  PERFORM set_config('request.jwt.claim.sub', v_u2::text, true);
  IF EXISTS (SELECT 1 FROM public.watchlists) THEN
    RAISE EXCEPTION 'RLS leak: user2 can see user1 watchlists';
  END IF;
  IF EXISTS (SELECT 1 FROM public.market_data_cache) THEN
    RAISE EXCEPTION 'RLS leak: authenticated user can read market_data_cache';
  END IF;
END $$;

ROLLBACK;
