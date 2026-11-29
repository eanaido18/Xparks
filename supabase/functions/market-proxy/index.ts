import { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import {
  buildL1Key,
  getL1,
  getL2,
  getTtlSeconds,
  setL1,
  tryAcquireRefreshLease,
  writeL2AndMaybePrune,
} from "./cache.ts";
import { fetchFinnhubQuote } from "./providers/finnhub.ts";
import { fetchTwelveDataKlines, fetchTwelveDataQuote } from "./providers/twelvedata.ts";
import { NormalizedCandle, SupportedSymbolRow, UpstreamError } from "./providers/types.ts";

const ALLOWED_INTERVALS = new Set(["1m", "5m", "15m", "1H", "4H", "1D", "1W"]);
const SYMBOL_REGEX = /^[A-Z0-9./:-]{1,20}$/;

const supabaseAdmin = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
);

// Per-isolate in-flight request coalescing + cached allowlist (10 min TTL)
const inFlightRequests = new Map<string, Promise<Record<string, unknown>>>();
let allowlistCache: { map: Map<string, SupportedSymbolRow>; expiresAt: number } | null = null;

function redactSecrets(message: string): string {
  return message.replace(/(apikey|token)=[^&\s]+/gi, "$1=[REDACTED]");
}

function buildCorsHeaders(req: Request): Record<string, string> {
  const configured = (Deno.env.get("ALLOWED_ORIGINS") ?? "")
    .split(",")
    .map((o) => o.trim())
    .filter(Boolean);
  const origin = req.headers.get("Origin") ?? "";
  let allowOrigin = "*";
  if (configured.length > 0) {
    allowOrigin = configured.includes(origin) ? origin : configured[0];
  }
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "GET, OPTIONS",
    "Vary": "Origin",
  };
}

async function getSupportedSymbol(symbol: string): Promise<SupportedSymbolRow | null> {
  if (!allowlistCache || allowlistCache.expiresAt <= Date.now()) {
    const { data, error } = await supabaseAdmin
      .from("supported_symbols")
      .select("symbol, display_name, asset_class, exchange, finnhub_symbol, twelvedata_symbol")
      .eq("is_active", true);

    if (!error && Array.isArray(data)) {
      const map = new Map<string, SupportedSymbolRow>();
      for (const row of data as SupportedSymbolRow[]) {
        map.set(row.symbol.toUpperCase(), row);
      }
      allowlistCache = { map, expiresAt: Date.now() + 600_000 };
    }
  }
  return allowlistCache?.map.get(symbol) ?? null;
}

function applyAfterFilter(
  payload: Record<string, unknown>,
  afterSec: number | null,
  limit: number,
): Record<string, unknown> {
  const rawCandles = payload.candles;
  if (!Array.isArray(rawCandles)) return payload;
  let candles = rawCandles as NormalizedCandle[];
  if (afterSec !== null) {
    candles = candles.filter((c) => c.time > afterSec);
  }
  if (candles.length > limit) {
    candles = candles.slice(candles.length - limit);
  }
  return { ...payload, candles };
}

function jsonResponse(
  body: Record<string, unknown>,
  status: number,
  corsHeaders: Record<string, string>,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
      ...extraHeaders,
    },
  });
}

async function fetchUpstreamWithRouting(
  type: "klines" | "quote",
  sym: SupportedSymbolRow,
  interval: string,
): Promise<Record<string, unknown>> {
  const fhKey = Deno.env.get("FINNHUB_API_KEY") ?? "";
  const tdKey = Deno.env.get("TWELVE_DATA_API_KEY") ?? "";

  if (type === "quote") {
    let lastErr: unknown = null;
    if (fhKey) {
      try {
        const quote = await fetchFinnhubQuote(sym, fhKey);
        return quote as unknown as Record<string, unknown>;
      } catch (e) {
        lastErr = e;
      }
    }
    if (tdKey) {
      const quote = await fetchTwelveDataQuote(sym, tdKey);
      return quote as unknown as Record<string, unknown>;
    }
    if (lastErr) throw lastErr;
    throw new UpstreamError("No quote provider API key configured", 502);
  }

  // Klines: Twelve Data only (Finnhub candles are premium-only)
  if (!tdKey) {
    throw new UpstreamError("TWELVE_DATA_API_KEY not configured", 502);
  }
  const klines = await fetchTwelveDataKlines(sym, interval, 500, tdKey);
  return klines as unknown as Record<string, unknown>;
}

Deno.serve(async (req: Request) => {
  const corsHeaders = buildCorsHeaders(req);
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const url = new URL(req.url);
    const typeParam = (url.searchParams.get("type") ?? "klines").trim();
    if (typeParam !== "klines" && typeParam !== "quote") {
      return jsonResponse({ error: "Invalid type (must be klines or quote)" }, 400, corsHeaders);
    }
    const type: "klines" | "quote" = typeParam;

    const symbol = (url.searchParams.get("symbol") ?? "").trim().toUpperCase();
    if (!symbol || !SYMBOL_REGEX.test(symbol)) {
      return jsonResponse({ error: "Invalid symbol format" }, 400, corsHeaders);
    }

    const interval = type === "quote" ? "" : (url.searchParams.get("interval") ?? "1D").trim();
    if (type === "klines" && !ALLOWED_INTERVALS.has(interval)) {
      return jsonResponse({ error: "Unsupported interval" }, 400, corsHeaders);
    }

    const limitRaw = Number(url.searchParams.get("limit") ?? 200);
    const limit = Number.isFinite(limitRaw) ? Math.min(Math.max(Math.trunc(limitRaw), 10), 500) : 200;

    const afterRaw = url.searchParams.get("after");
    const afterSec = afterRaw !== null && /^\d+$/.test(afterRaw) ? Number(afterRaw) : null;

    const symRow = await getSupportedSymbol(symbol);
    if (!symRow) {
      return jsonResponse({ error: `Unsupported symbol: ${symbol}` }, 400, corsHeaders);
    }

    const ttlSec = getTtlSeconds(type, interval);
    const l1Key = buildL1Key(type, symbol, interval);
    const cacheControl = `public, max-age=${ttlSec}`;

    // 1. L1 Isolate RAM Hit
    const l1Hit = getL1(l1Key);
    if (l1Hit) {
      const body = type === "klines" ? applyAfterFilter(l1Hit, afterSec, limit) : l1Hit;
      return jsonResponse(body, 200, corsHeaders, {
        "X-Cache": "HIT-L1",
        "X-Provider": String(body.provider ?? "cache"),
        "Cache-Control": cacheControl,
      });
    }

    // 2. L2 PostgreSQL Cache Check
    const l2Hit = await getL2(supabaseAdmin, type, symbol, interval);
    if (l2Hit && l2Hit.isFresh) {
      setL1(l1Key, l2Hit.payload, ttlSec);
      const body = type === "klines" ? applyAfterFilter(l2Hit.payload, afterSec, limit) : l2Hit.payload;
      return jsonResponse(body, 200, corsHeaders, {
        "X-Cache": "HIT-L2",
        "X-Provider": String(body.provider ?? l2Hit.provider),
        "Cache-Control": cacheControl,
      });
    }

    // 3. If L2 exists (stale) and another isolate holds refresh lease, return stale L2 immediately
    if (l2Hit && !(await tryAcquireRefreshLease(supabaseAdmin, type, symbol, interval))) {
      const staleBody = {
        ...(type === "klines" ? applyAfterFilter(l2Hit.payload, afterSec, limit) : l2Hit.payload),
        stale: true,
      };
      return jsonResponse(staleBody, 200, corsHeaders, {
        "X-Cache": "STALE",
        "X-Provider": "cache",
        "Cache-Control": "public, max-age=15",
      });
    }

    // 4. Per-isolate in-flight coalescing
    let pending = inFlightRequests.get(l1Key);
    if (!pending) {
      pending = (async () => {
        const fresh = await fetchUpstreamWithRouting(type, symRow, interval);
        setL1(l1Key, fresh, ttlSec);
        await writeL2AndMaybePrune(
          supabaseAdmin,
          type,
          symbol,
          interval,
          String(fresh.provider ?? "twelvedata"),
          fresh,
          ttlSec,
        );
        return fresh;
      })();
      inFlightRequests.set(l1Key, pending);
    }

    try {
      const fresh = await pending;
      const body = type === "klines" ? applyAfterFilter(fresh, afterSec, limit) : fresh;
      return jsonResponse(body, 200, corsHeaders, {
        "X-Cache": "MISS",
        "X-Provider": String(body.provider ?? "twelvedata"),
        "Cache-Control": cacheControl,
      });
    } catch (upstreamErr) {
      // Stale L2 fallback when upstream fails or rate-limits
      if (l2Hit) {
        const staleBody = {
          ...(type === "klines" ? applyAfterFilter(l2Hit.payload, afterSec, limit) : l2Hit.payload),
          stale: true,
        };
        return jsonResponse(staleBody, 200, corsHeaders, {
          "X-Cache": "STALE",
          "X-Provider": "cache",
          "Cache-Control": "public, max-age=15",
        });
      }

      if (upstreamErr instanceof UpstreamError && upstreamErr.isRateLimit) {
        return jsonResponse(
          { error: "Upstream rate limit exceeded", retryAfterSec: 60 },
          429,
          corsHeaders,
        );
      }

      const rawMsg = upstreamErr instanceof Error ? upstreamErr.message : String(upstreamErr);
      console.error("market-proxy upstream error:", redactSecrets(rawMsg));
      return jsonResponse({ error: "Upstream unavailable" }, 502, corsHeaders);
    } finally {
      inFlightRequests.delete(l1Key);
    }
  } catch (err) {
    const rawMsg = err instanceof Error ? err.message : String(err);
    console.error("market-proxy internal error:", redactSecrets(rawMsg));
    return jsonResponse({ error: "Upstream unavailable" }, 502, corsHeaders);
  }
});
