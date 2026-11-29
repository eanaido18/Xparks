import { QuotePayload, SupportedSymbolRow, UpstreamError } from "./types.ts";

export async function fetchFinnhubQuote(
  sym: SupportedSymbolRow,
  apiKey: string,
): Promise<QuotePayload> {
  const providerSymbol = sym.finnhub_symbol ?? sym.symbol;
  const url = `https://finnhub.io/api/v1/quote?symbol=${encodeURIComponent(providerSymbol)}&token=${encodeURIComponent(apiKey)}`;
  const res = await fetch(url);

  if (res.status === 429) {
    throw new UpstreamError("Finnhub rate limit exceeded", 429, true);
  }
  if (!res.ok) {
    throw new UpstreamError(`Finnhub HTTP ${res.status}`, res.status);
  }

  const q = (await res.json()) as Record<string, unknown>;
  const price = Number(q.c ?? 0);
  if (!Number.isFinite(price) || price <= 0) {
    throw new UpstreamError(`Finnhub returned empty quote for ${sym.symbol}`, 404);
  }

  return {
    symbol: sym.symbol,
    provider: "finnhub",
    stale: false,
    price,
    changePercent: Number(q.dp ?? 0),
    high: Number(q.h ?? price),
    low: Number(q.l ?? price),
    timestamp: Number(q.t ?? Math.floor(Date.now() / 1000)),
  };
}
