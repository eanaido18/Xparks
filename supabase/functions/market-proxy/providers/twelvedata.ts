import {
  KlinesPayload,
  NormalizedCandle,
  QuotePayload,
  SupportedSymbolRow,
  UpstreamError,
} from "./types.ts";

const INTERVAL_MAP: Record<string, string> = {
  "1m": "1min",
  "5m": "5min",
  "15m": "15min",
  "1H": "1h",
  "4H": "4h",
  "1D": "1day",
  "1W": "1week",
};

function parseTwelveDataError(body: Record<string, unknown>, httpStatus: number): UpstreamError {
  const code = Number(body.code ?? httpStatus);
  const message = String(body.message ?? "Twelve Data upstream error");
  const isRateLimit = code === 429 || httpStatus === 429 || /credit|limit/i.test(message);
  return new UpstreamError(message, isRateLimit ? 429 : (httpStatus || 502), isRateLimit);
}

export async function fetchTwelveDataQuote(
  sym: SupportedSymbolRow,
  apiKey: string,
): Promise<QuotePayload> {
  const providerSymbol = sym.twelvedata_symbol ?? sym.symbol;
  const url =
    `https://api.twelvedata.com/quote?symbol=${encodeURIComponent(providerSymbol)}` +
    `&timezone=UTC&apikey=${encodeURIComponent(apiKey)}`;

  const res = await fetch(url);
  if (res.status === 429) {
    throw new UpstreamError("Twelve Data rate limit exceeded", 429, true);
  }

  const q = (await res.json()) as Record<string, unknown>;
  if (!res.ok || q.status === "error") {
    throw parseTwelveDataError(q, res.status);
  }

  const price = Number(q.close ?? 0);
  if (!Number.isFinite(price) || price <= 0) {
    throw new UpstreamError(`Twelve Data empty quote for ${sym.symbol}`, 502);
  }

  return {
    symbol: sym.symbol,
    provider: "twelvedata",
    stale: false,
    price,
    changePercent: Number(q.percent_change ?? 0),
    high: Number(q.high ?? price),
    low: Number(q.low ?? price),
    timestamp: Number(q.timestamp ?? Math.floor(Date.now() / 1000)),
  };
}

export async function fetchTwelveDataKlines(
  sym: SupportedSymbolRow,
  interval: string,
  limit: number,
  apiKey: string,
): Promise<KlinesPayload> {
  const tdInterval = INTERVAL_MAP[interval];
  if (!tdInterval) {
    throw new UpstreamError(`Unsupported interval ${interval}`, 400);
  }

  const providerSymbol = sym.twelvedata_symbol ?? sym.symbol;
  const url =
    `https://api.twelvedata.com/time_series?symbol=${encodeURIComponent(providerSymbol)}` +
    `&interval=${tdInterval}&outputsize=${limit}&timezone=UTC&apikey=${encodeURIComponent(apiKey)}`;

  const res = await fetch(url);
  if (res.status === 429) {
    throw new UpstreamError("Twelve Data rate limit exceeded", 429, true);
  }

  const body = (await res.json()) as Record<string, unknown>;
  if (!res.ok || body.status === "error" || !Array.isArray(body.values)) {
    throw parseTwelveDataError(body, res.status);
  }

  const candles: NormalizedCandle[] = [];
  for (const raw of body.values as Array<Record<string, string>>) {
    const dt = raw.datetime.trim();
    const iso = dt.includes("T")
      ? `${dt}Z`
      : (dt.includes(" ") ? `${dt.replace(" ", "T")}Z` : `${dt}T00:00:00Z`);
    const time = Math.floor(new Date(iso).getTime() / 1000);
    if (!Number.isFinite(time)) continue;
    candles.push({
      time,
      open: Number(raw.open),
      high: Number(raw.high),
      low: Number(raw.low),
      close: Number(raw.close),
      volume: Number(raw.volume ?? 0),
    });
  }

  candles.sort((a, b) => a.time - b.time);

  return {
    symbol: sym.symbol,
    interval,
    provider: "twelvedata",
    stale: false,
    candles,
  };
}
