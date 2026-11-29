export interface SupportedSymbolRow {
  symbol: string;
  display_name: string;
  asset_class: "stock" | "forex";
  exchange: string;
  finnhub_symbol: string | null;
  twelvedata_symbol: string | null;
}

export interface NormalizedCandle {
  time: number;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
}

export interface KlinesPayload {
  symbol: string;
  interval: string;
  provider: "twelvedata" | "cache";
  stale: boolean;
  candles: NormalizedCandle[];
}

export interface QuotePayload {
  symbol: string;
  provider: "finnhub" | "twelvedata" | "cache";
  stale: boolean;
  price: number;
  changePercent: number;
  high: number;
  low: number;
  timestamp: number;
}

export class UpstreamError extends Error {
  constructor(
    message: string,
    public readonly status: number,
    public readonly isRateLimit = false,
  ) {
    super(message);
  }
}
