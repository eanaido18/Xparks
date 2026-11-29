-- ============================================================================
-- Xparks MVP - Initial Schema (Zero-Cost Optimized + Full RLS + Hardened RPCs)
-- Matches docs/API_CONTRACTS.md v2 (§3.3) & CP-1B Change Requests
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. PROFILES (1:1 with auth.users)
-- ----------------------------------------------------------------------------
CREATE TABLE public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT,
  avatar_url TEXT,
  tier TEXT NOT NULL DEFAULT 'free' CHECK (tier IN ('free', 'pro')),
  preferences JSONB NOT NULL DEFAULT '{"theme":"dark","default_timeframe":"1H"}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 2. SUPPORTED SYMBOLS ALLOWLIST (Stocks & Forex for market-proxy)
-- ----------------------------------------------------------------------------
CREATE TABLE public.supported_symbols (
  symbol TEXT PRIMARY KEY,
  display_name TEXT NOT NULL,
  asset_class TEXT NOT NULL CHECK (asset_class IN ('stock', 'forex')),
  exchange TEXT NOT NULL,
  finnhub_symbol TEXT,
  twelvedata_symbol TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true
);

INSERT INTO public.supported_symbols
  (symbol, display_name, asset_class, exchange, finnhub_symbol, twelvedata_symbol)
VALUES
  ('AAPL', 'Apple Inc.', 'stock', 'NASDAQ', 'AAPL', 'AAPL'),
  ('MSFT', 'Microsoft Corp.', 'stock', 'NASDAQ', 'MSFT', 'MSFT'),
  ('NVDA', 'NVIDIA Corp.', 'stock', 'NASDAQ', 'NVDA', 'NVDA'),
  ('GOOGL', 'Alphabet Inc.', 'stock', 'NASDAQ', 'GOOGL', 'GOOGL'),
  ('AMZN', 'Amazon.com Inc.', 'stock', 'NASDAQ', 'AMZN', 'AMZN'),
  ('META', 'Meta Platforms Inc.', 'stock', 'NASDAQ', 'META', 'META'),
  ('TSLA', 'Tesla Inc.', 'stock', 'NASDAQ', 'TSLA', 'TSLA'),
  ('NFLX', 'Netflix Inc.', 'stock', 'NASDAQ', 'NFLX', 'NFLX'),
  ('AMD', 'Advanced Micro Devices', 'stock', 'NASDAQ', 'AMD', 'AMD'),
  ('JPM', 'JPMorgan Chase & Co.', 'stock', 'NYSE', 'JPM', 'JPM'),
  ('V', 'Visa Inc.', 'stock', 'NYSE', 'V', 'V'),
  ('DIS', 'Walt Disney Co.', 'stock', 'NYSE', 'DIS', 'DIS'),
  ('INTC', 'Intel Corp.', 'stock', 'NASDAQ', 'INTC', 'INTC'),
  ('SPY', 'SPDR S&P 500 ETF', 'stock', 'NYSE', 'SPY', 'SPY'),
  ('QQQ', 'Invesco QQQ Trust', 'stock', 'NASDAQ', 'QQQ', 'QQQ'),
  ('EUR/USD', 'Euro / US Dollar', 'forex', 'FOREX', 'OANDA:EUR_USD', 'EUR/USD'),
  ('GBP/USD', 'British Pound / US Dollar', 'forex', 'FOREX', 'OANDA:GBP_USD', 'GBP/USD'),
  ('USD/JPY', 'US Dollar / Japanese Yen', 'forex', 'FOREX', 'OANDA:USD_JPY', 'USD/JPY'),
  ('AUD/USD', 'Australian Dollar / US Dollar', 'forex', 'FOREX', 'OANDA:AUD_USD', 'AUD/USD'),
  ('USD/CAD', 'US Dollar / Canadian Dollar', 'forex', 'FOREX', 'OANDA:USD_CAD', 'USD/CAD'),
  ('USD/CHF', 'US Dollar / Swiss Franc', 'forex', 'FOREX', 'OANDA:USD_CHF', 'USD/CHF'),
  ('NZD/USD', 'New Zealand Dollar / US Dollar', 'forex', 'FOREX', 'OANDA:NZD_USD', 'NZD/USD'),
  ('EUR/GBP', 'Euro / British Pound', 'forex', 'FOREX', 'OANDA:EUR_GBP', 'EUR/GBP'),
  ('EUR/JPY', 'Euro / Japanese Yen', 'forex', 'FOREX', 'OANDA:EUR_JPY', 'EUR/JPY'),
  ('XAU/USD', 'Gold / US Dollar', 'forex', 'FOREX', 'OANDA:XAU_USD', 'XAU/USD')
ON CONFLICT (symbol) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 3. CHART WORKSPACES (1 row per user+symbol; drawings & indicators as JSONB)
-- ----------------------------------------------------------------------------
CREATE TABLE public.chart_workspaces (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  asset_class TEXT NOT NULL DEFAULT 'crypto' CHECK (asset_class IN ('crypto', 'stock', 'forex')),
  timeframe TEXT NOT NULL DEFAULT '1H',
  chart_type TEXT NOT NULL DEFAULT 'candlestick' CHECK (chart_type IN ('candlestick', 'line', 'area')),
  drawings JSONB NOT NULL DEFAULT '[]'::jsonb,
  indicators JSONB NOT NULL DEFAULT '[]'::jsonb,
  layout_config JSONB NOT NULL DEFAULT '{}'::jsonb,
  payload_hash TEXT NOT NULL DEFAULT '',
  version INTEGER NOT NULL DEFAULT 1,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_workspace_user_symbol UNIQUE (user_id, symbol),
  CONSTRAINT chk_drawings_size CHECK (pg_column_size(drawings) <= 262144),
  CONSTRAINT chk_indicators_size CHECK (pg_column_size(indicators) <= 262144),
  CONSTRAINT chk_drawings_is_array CHECK (jsonb_typeof(drawings) = 'array'),
  CONSTRAINT chk_indicators_is_array CHECK (jsonb_typeof(indicators) = 'array')
);

CREATE INDEX idx_workspaces_user_updated ON public.chart_workspaces (user_id, updated_at DESC);

-- ----------------------------------------------------------------------------
-- 4. WATCHLISTS (Max 30 symbols per user; trigger fires on INSERT only)
-- ----------------------------------------------------------------------------
CREATE TABLE public.watchlists (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  display_name TEXT NOT NULL,
  asset_class TEXT NOT NULL DEFAULT 'crypto' CHECK (asset_class IN ('crypto', 'stock', 'forex')),
  exchange TEXT NOT NULL DEFAULT 'BINANCE',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_watchlist_user_symbol UNIQUE (user_id, symbol)
);

CREATE INDEX idx_watchlists_user_order ON public.watchlists (user_id, sort_order ASC);

CREATE OR REPLACE FUNCTION public.enforce_watchlist_limit()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  SELECT COUNT(*) INTO v_count
  FROM public.watchlists
  WHERE user_id = NEW.user_id;

  IF v_count >= 30 THEN
    RAISE EXCEPTION 'QUOTA_WATCHLIST: Watchlist limit reached (max 30 symbols on Free Tier)'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

-- Fires on INSERT ONLY so plain UPDATE reorder at 30 rows never fails.
CREATE TRIGGER trg_watchlist_limit
  BEFORE INSERT ON public.watchlists
  FOR EACH ROW EXECUTE FUNCTION public.enforce_watchlist_limit();

-- ----------------------------------------------------------------------------
-- 5. PRICE ALERTS (Max 20 active alerts per user)
-- ----------------------------------------------------------------------------
CREATE TABLE public.price_alerts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  asset_class TEXT NOT NULL DEFAULT 'crypto' CHECK (asset_class IN ('crypto', 'stock', 'forex')),
  condition TEXT NOT NULL CHECK (condition IN ('crossing_up', 'crossing_down', 'gte', 'lte')),
  target_price NUMERIC(24, 8) NOT NULL CHECK (target_price > 0),
  note TEXT NOT NULL DEFAULT '',
  is_active BOOLEAN NOT NULL DEFAULT true,
  triggered_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_alerts_active_symbol
  ON public.price_alerts (symbol, is_active)
  WHERE is_active = true;
CREATE INDEX idx_alerts_user ON public.price_alerts (user_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.enforce_alert_limit()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_active INTEGER;
BEGIN
  IF NEW.is_active IS TRUE THEN
    SELECT COUNT(*) INTO v_active
    FROM public.price_alerts
    WHERE user_id = NEW.user_id
      AND is_active = true
      AND id <> COALESCE(NEW.id, '00000000-0000-0000-0000-000000000000'::uuid);

    IF v_active >= 20 THEN
      RAISE EXCEPTION 'QUOTA_ALERTS: Active alerts limit reached (max 20 on Free Tier)'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_alert_limit
  BEFORE INSERT OR UPDATE OF is_active ON public.price_alerts
  FOR EACH ROW EXECUTE FUNCTION public.enforce_alert_limit();

-- ----------------------------------------------------------------------------
-- 6. PAPER TRADING ($10,000 Virtual Portfolio + Positions + Orders)
--    SELECT-only RLS; all mutations via hardened SECURITY DEFINER RPCs.
-- ----------------------------------------------------------------------------
CREATE TABLE public.virtual_portfolios (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  cash_balance NUMERIC(24, 8) NOT NULL DEFAULT 10000.00000000 CHECK (cash_balance >= 0),
  initial_balance NUMERIC(24, 8) NOT NULL DEFAULT 10000.00000000,
  currency TEXT NOT NULL DEFAULT 'USD',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE public.paper_positions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  asset_class TEXT NOT NULL DEFAULT 'crypto' CHECK (asset_class IN ('crypto', 'stock', 'forex')),
  quantity NUMERIC(20, 8) NOT NULL CHECK (quantity >= 0),
  avg_entry_price NUMERIC(24, 8) NOT NULL CHECK (avg_entry_price > 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT uq_position_user_symbol UNIQUE (user_id, symbol)
);

CREATE TABLE public.paper_orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  asset_class TEXT NOT NULL DEFAULT 'crypto' CHECK (asset_class IN ('crypto', 'stock', 'forex')),
  side TEXT NOT NULL CHECK (side IN ('buy', 'sell')),
  order_type TEXT NOT NULL DEFAULT 'market' CHECK (order_type IN ('market', 'limit')),
  quantity NUMERIC(20, 8) NOT NULL CHECK (quantity > 0),
  execution_price NUMERIC(24, 8) NOT NULL CHECK (execution_price > 0),
  notional_value NUMERIC(24, 8) NOT NULL CHECK (notional_value > 0),
  status TEXT NOT NULL DEFAULT 'filled' CHECK (status IN ('pending', 'filled', 'cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_paper_orders_user_time ON public.paper_orders (user_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 7. SERVER-SIDE L2 MARKET CACHE (Edge Function service_role only)
-- ----------------------------------------------------------------------------
CREATE TABLE public.market_data_cache (
  type TEXT NOT NULL CHECK (type IN ('klines', 'quote')),
  symbol TEXT NOT NULL,
  interval TEXT NOT NULL DEFAULT '',
  provider TEXT NOT NULL,
  payload JSONB NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  refreshing_until TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (type, symbol, interval)
);

CREATE INDEX idx_market_cache_expires ON public.market_data_cache (expires_at);

-- ----------------------------------------------------------------------------
-- 8. AUTO-PROVISIONING TRIGGER (Profile + $10,000 Virtual Portfolio)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (id, display_name, avatar_url)
  VALUES (
    NEW.id,
    COALESCE(
      NEW.raw_user_meta_data->>'display_name',
      NEW.raw_user_meta_data->>'full_name',
      split_part(COALESCE(NEW.email, ''), '@', 1)
    ),
    NEW.raw_user_meta_data->>'avatar_url'
  ) ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.virtual_portfolios (user_id, cash_balance, initial_balance)
  VALUES (NEW.id, 10000.00000000, 10000.00000000)
  ON CONFLICT (user_id) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ----------------------------------------------------------------------------
-- 9. HARDENED RPCs (SECURITY DEFINER, search_path='', auth.uid() only)
-- ----------------------------------------------------------------------------

-- 9.1 execute_paper_order
CREATE OR REPLACE FUNCTION public.execute_paper_order(
  p_symbol TEXT,
  p_asset_class TEXT,
  p_side TEXT,
  p_quantity NUMERIC,
  p_price NUMERIC
)
RETURNS public.paper_orders
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_qty NUMERIC(20, 8);
  v_price NUMERIC(24, 8);
  v_cost NUMERIC(24, 8);
  v_balance NUMERIC(24, 8);
  v_pos public.paper_positions;
  v_order public.paper_orders;
  v_sell_qty NUMERIC(20, 8);
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Unauthorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_symbol IS NULL OR btrim(p_symbol) = '' THEN
    RAISE EXCEPTION 'INVALID_SYMBOL: Symbol is required' USING ERRCODE = 'P0001';
  END IF;

  IF p_asset_class NOT IN ('crypto', 'stock', 'forex') THEN
    RAISE EXCEPTION 'INVALID_ASSET_CLASS: Invalid asset class' USING ERRCODE = 'P0001';
  END IF;

  IF p_price IS NULL OR p_price = 'NaN'::numeric OR p_price = 'Infinity'::numeric
     OR p_price = '-Infinity'::numeric OR p_price <= 0 THEN
    RAISE EXCEPTION 'INVALID_PRICE: Price must be finite and positive' USING ERRCODE = 'P0001';
  END IF;

  IF p_quantity IS NULL OR p_quantity = 'NaN'::numeric OR p_quantity = 'Infinity'::numeric
     OR p_quantity = '-Infinity'::numeric OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: Quantity must be finite and positive' USING ERRCODE = 'P0001';
  END IF;

  v_qty := round(p_quantity, 8);
  v_price := round(p_price, 8);
  IF v_qty <= 0 THEN
    RAISE EXCEPTION 'INVALID_QUANTITY: Quantity rounded to zero' USING ERRCODE = 'P0001';
  END IF;

  IF v_price <= 0 THEN
    RAISE EXCEPTION 'INVALID_PRICE: Price rounded to zero' USING ERRCODE = 'P0001';
  END IF;

  SELECT cash_balance INTO v_balance
  FROM public.virtual_portfolios
  WHERE user_id = v_uid
  FOR UPDATE;

  IF NOT FOUND THEN
    INSERT INTO public.virtual_portfolios (user_id, cash_balance, initial_balance)
    VALUES (v_uid, 10000.00000000, 10000.00000000)
    RETURNING cash_balance INTO v_balance;
  END IF;

  IF p_side = 'buy' THEN
    v_cost := round(v_qty * v_price, 8);
    IF v_cost <= 0 THEN
      RAISE EXCEPTION 'INVALID_NOTIONAL: Notional value must be positive' USING ERRCODE = 'P0001';
    END IF;
    IF v_balance < v_cost THEN
      RAISE EXCEPTION 'INSUFFICIENT_FUNDS: Available % < required %', v_balance, v_cost
        USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.virtual_portfolios
      SET cash_balance = cash_balance - v_cost,
          updated_at = now()
      WHERE user_id = v_uid;

    SELECT * INTO v_pos
    FROM public.paper_positions
    WHERE user_id = v_uid AND symbol = p_symbol
    FOR UPDATE;

    IF FOUND THEN
      UPDATE public.paper_positions
        SET avg_entry_price = round(
              ((quantity * avg_entry_price) + (v_qty * v_price)) / (quantity + v_qty),
              8
            ),
            quantity = quantity + v_qty,
            updated_at = now()
        WHERE id = v_pos.id;
    ELSE
      INSERT INTO public.paper_positions (user_id, symbol, asset_class, quantity, avg_entry_price)
      VALUES (v_uid, p_symbol, p_asset_class, v_qty, v_price);
    END IF;

    v_sell_qty := v_qty;

  ELSIF p_side = 'sell' THEN
    SELECT * INTO v_pos
    FROM public.paper_positions
    WHERE user_id = v_uid AND symbol = p_symbol
    FOR UPDATE;

    IF NOT FOUND OR v_qty > v_pos.quantity + 0.00000001 THEN
      RAISE EXCEPTION 'INSUFFICIENT_POSITION: Not enough quantity to sell'
        USING ERRCODE = 'P0001';
    END IF;

    -- Full-close rule removes floating/decimal dust rows
    IF v_qty >= v_pos.quantity - 0.00000001 THEN
      v_sell_qty := v_pos.quantity;
      DELETE FROM public.paper_positions WHERE id = v_pos.id;
    ELSE
      v_sell_qty := v_qty;
      UPDATE public.paper_positions
        SET quantity = quantity - v_sell_qty,
            updated_at = now()
        WHERE id = v_pos.id;
    END IF;

    v_cost := round(v_sell_qty * v_price, 8);
    IF v_cost <= 0 THEN
      RAISE EXCEPTION 'INVALID_NOTIONAL: Notional value must be positive' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.virtual_portfolios
      SET cash_balance = cash_balance + v_cost,
          updated_at = now()
      WHERE user_id = v_uid;

  ELSE
    RAISE EXCEPTION 'INVALID_SIDE: Side must be buy or sell' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.paper_orders (
    user_id, symbol, asset_class, side, order_type, quantity, execution_price, notional_value, status
  )
  VALUES (
    v_uid, p_symbol, p_asset_class, p_side, 'market', v_sell_qty, v_price, v_cost, 'filled'
  )
  RETURNING * INTO v_order;

  RETURN v_order;
END;
$$;

-- 9.2 reset_virtual_portfolio
CREATE OR REPLACE FUNCTION public.reset_virtual_portfolio()
RETURNS public.virtual_portfolios
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_portfolio public.virtual_portfolios;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Unauthorized' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.paper_positions WHERE user_id = v_uid;
  DELETE FROM public.paper_orders WHERE user_id = v_uid;

  INSERT INTO public.virtual_portfolios (user_id, cash_balance, initial_balance, updated_at)
  VALUES (v_uid, 10000.00000000, 10000.00000000, now())
  ON CONFLICT (user_id) DO UPDATE
    SET cash_balance = 10000.00000000,
        initial_balance = 10000.00000000,
        updated_at = now()
  RETURNING * INTO v_portfolio;

  RETURN v_portfolio;
END;
$$;

-- 9.3 save_workspace (optimistic locking on expected version)
CREATE OR REPLACE FUNCTION public.save_workspace(
  p_symbol TEXT,
  p_asset_class TEXT,
  p_payload JSONB,
  p_hash TEXT,
  p_expected_version INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_tf TEXT := COALESCE(p_payload->>'tf', '1H');
  v_ct TEXT := COALESCE(p_payload->>'ct', 'candlestick');
  v_drawings JSONB := COALESCE(p_payload->'d', '[]'::jsonb);
  v_indicators JSONB := COALESCE(p_payload->'i', '[]'::jsonb);
  v_new_version INTEGER;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Unauthorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_expected_version = 0 THEN
    BEGIN
      INSERT INTO public.chart_workspaces (
        user_id, symbol, asset_class, timeframe, chart_type,
        drawings, indicators, payload_hash, version, updated_at
      )
      VALUES (
        v_uid, p_symbol, p_asset_class, v_tf, v_ct,
        v_drawings, v_indicators, COALESCE(p_hash, ''), 1, now()
      )
      RETURNING version INTO v_new_version;
      RETURN v_new_version;
    EXCEPTION WHEN unique_violation THEN
      RAISE EXCEPTION 'VERSION_CONFLICT: Workspace already exists on cloud'
        USING ERRCODE = 'P0001';
    END;
  END IF;

  UPDATE public.chart_workspaces
    SET asset_class = p_asset_class,
        timeframe = v_tf,
        chart_type = v_ct,
        drawings = v_drawings,
        indicators = v_indicators,
        payload_hash = COALESCE(p_hash, ''),
        version = version + 1,
        updated_at = now()
    WHERE user_id = v_uid
      AND symbol = p_symbol
      AND version = p_expected_version
    RETURNING version INTO v_new_version;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'VERSION_CONFLICT: Expected version % did not match', p_expected_version
      USING ERRCODE = 'P0001';
  END IF;

  RETURN v_new_version;
END;
$$;

-- 9.4 merge_guest_watchlist (atomic guest -> cloud merge capped at 30)
CREATE OR REPLACE FUNCTION public.merge_guest_watchlist(p_symbols JSONB)
RETURNS TEXT[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_count INTEGER;
  v_next_order INTEGER;
  v_elem JSONB;
  v_sym TEXT;
  v_exists BOOLEAN;
  v_dropped TEXT[] := ARRAY[]::TEXT[];
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Unauthorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_symbols IS NULL OR jsonb_typeof(p_symbols) <> 'array' THEN
    RETURN v_dropped;
  END IF;

  -- Serialize concurrent watchlist merges per user
  PERFORM 1 FROM public.profiles WHERE id = v_uid FOR UPDATE;

  SELECT COUNT(*), COALESCE(MAX(sort_order), -1) + 1
  INTO v_count, v_next_order
  FROM public.watchlists
  WHERE user_id = v_uid;

  FOR v_elem IN SELECT value FROM jsonb_array_elements(p_symbols)
  LOOP
    v_sym := upper(btrim(COALESCE(v_elem->>'symbol', '')));
    IF v_sym = '' THEN
      CONTINUE;
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM public.watchlists WHERE user_id = v_uid AND symbol = v_sym
    ) INTO v_exists;

    IF v_exists THEN
      CONTINUE;
    END IF;

    IF v_count >= 30 THEN
      v_dropped := array_append(v_dropped, v_sym);
      CONTINUE;
    END IF;

    INSERT INTO public.watchlists (
      user_id, symbol, display_name, asset_class, exchange, sort_order
    )
    VALUES (
      v_uid,
      v_sym,
      COALESCE(NULLIF(v_elem->>'display_name', ''), v_sym),
      COALESCE(NULLIF(v_elem->>'asset_class', ''), 'crypto'),
      COALESCE(NULLIF(v_elem->>'exchange', ''), 'BINANCE'),
      v_next_order
    );

    v_count := v_count + 1;
    v_next_order := v_next_order + 1;
  END LOOP;

  RETURN v_dropped;
END;
$$;

-- 9.5 mark_alert_triggered (idempotent trigger mark)
CREATE OR REPLACE FUNCTION public.mark_alert_triggered(p_alert_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Unauthorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.price_alerts
    SET is_active = false,
        triggered_at = now()
    WHERE id = p_alert_id
      AND user_id = v_uid
      AND is_active = true
    RETURNING id INTO v_id;

  RETURN FOUND;
END;
$$;

-- Lock down RPC execution strictly to authenticated users
REVOKE ALL ON FUNCTION public.execute_paper_order(TEXT, TEXT, TEXT, NUMERIC, NUMERIC) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.execute_paper_order(TEXT, TEXT, TEXT, NUMERIC, NUMERIC) TO authenticated;

REVOKE ALL ON FUNCTION public.reset_virtual_portfolio() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reset_virtual_portfolio() TO authenticated;

REVOKE ALL ON FUNCTION public.save_workspace(TEXT, TEXT, JSONB, TEXT, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_workspace(TEXT, TEXT, JSONB, TEXT, INTEGER) TO authenticated;

REVOKE ALL ON FUNCTION public.merge_guest_watchlist(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merge_guest_watchlist(JSONB) TO authenticated;

REVOKE ALL ON FUNCTION public.mark_alert_triggered(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_alert_triggered(UUID) TO authenticated;

-- ----------------------------------------------------------------------------
-- 10. ROW LEVEL SECURITY (RLS)
-- ----------------------------------------------------------------------------
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.supported_symbols ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chart_workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.watchlists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.price_alerts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.virtual_portfolios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.paper_positions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.paper_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.market_data_cache ENABLE ROW LEVEL SECURITY;

-- Profiles
CREATE POLICY "profiles_select_own" ON public.profiles
  FOR SELECT USING (auth.uid() = id);
CREATE POLICY "profiles_update_own" ON public.profiles
  FOR UPDATE USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

-- Supported Symbols (read-only allowlist)
CREATE POLICY "supported_symbols_select_public" ON public.supported_symbols
  FOR SELECT TO anon, authenticated USING (is_active = true);

-- Chart Workspaces (reads/deletes own; writes via save_workspace RPC)
CREATE POLICY "workspaces_select_own" ON public.chart_workspaces
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "workspaces_delete_own" ON public.chart_workspaces
  FOR DELETE USING (auth.uid() = user_id);

-- Watchlists (own-row CRUD; limit trigger fires on INSERT only)
CREATE POLICY "watchlists_select_own" ON public.watchlists
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "watchlists_insert_own" ON public.watchlists
  FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "watchlists_update_own" ON public.watchlists
  FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
CREATE POLICY "watchlists_delete_own" ON public.watchlists
  FOR DELETE USING (auth.uid() = user_id);

-- Price Alerts (own-row read/create/delete; triggers via mark_alert_triggered RPC)
CREATE POLICY "alerts_select_own" ON public.price_alerts
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "alerts_insert_own" ON public.price_alerts
  FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "alerts_delete_own" ON public.price_alerts
  FOR DELETE USING (auth.uid() = user_id);

-- Paper Trading (SELECT-only; zero client INSERT/UPDATE/DELETE policies)
CREATE POLICY "portfolios_select_own" ON public.virtual_portfolios
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "positions_select_own" ON public.paper_positions
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "orders_select_own" ON public.paper_orders
  FOR SELECT USING (auth.uid() = user_id);

-- Market Data Cache (service_role only; deny public clients)
CREATE POLICY "market_cache_deny_all" ON public.market_data_cache
  FOR ALL USING (false);
