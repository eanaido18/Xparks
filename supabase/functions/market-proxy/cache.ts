import { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

interface MemoryEntry<T> {
  data: T;
  expiresAtMs: number;
}

export interface L2CacheHit {
  payload: Record<string, unknown>;
  provider: string;
  isFresh: boolean;
}

const MAX_L1_ENTRIES = 500;
const l1Cache = new Map<string, MemoryEntry<Record<string, unknown>>>();

export function getTtlSeconds(type: "klines" | "quote", interval: string): number {
  if (type === "quote") return 60;
  return interval === "1D" || interval === "1W" ? 3600 : 60;
}

export function buildL1Key(
  type: "klines" | "quote",
  symbol: string,
  interval: string,
): string {
  return `${type}:${symbol}:${interval}`;
}

export function getL1(key: string): Record<string, unknown> | null {
  const hit = l1Cache.get(key);
  if (!hit) return null;
  if (hit.expiresAtMs <= Date.now()) {
    l1Cache.delete(key);
    return null;
  }
  // Refresh LRU insertion order
  l1Cache.delete(key);
  l1Cache.set(key, hit);
  return hit.data;
}

export function setL1(key: string, data: Record<string, unknown>, ttlSec: number): void {
  if (l1Cache.size >= MAX_L1_ENTRIES) {
    const oldestKey = l1Cache.keys().next().value;
    if (oldestKey) l1Cache.delete(oldestKey);
  }
  l1Cache.set(key, { data, expiresAtMs: Date.now() + ttlSec * 1000 });
}

export async function getL2(
  supabaseAdmin: SupabaseClient,
  type: "klines" | "quote",
  symbol: string,
  interval: string,
): Promise<L2CacheHit | null> {
  const { data } = await supabaseAdmin
    .from("market_data_cache")
    .select("payload, provider, expires_at")
    .eq("type", type)
    .eq("symbol", symbol)
    .eq("interval", interval)
    .maybeSingle();

  if (!data?.payload) return null;
  const expiresAtMs = new Date(data.expires_at as string).getTime();
  return {
    payload: data.payload as Record<string, unknown>,
    provider: String(data.provider ?? "cache"),
    isFresh: expiresAtMs > Date.now(),
  };
}

export async function tryAcquireRefreshLease(
  supabaseAdmin: SupabaseClient,
  type: "klines" | "quote",
  symbol: string,
  interval: string,
): Promise<boolean> {
  const nowIso = new Date().toISOString();
  const leaseUntilIso = new Date(Date.now() + 10_000).toISOString();

  const { data } = await supabaseAdmin
    .from("market_data_cache")
    .update({ refreshing_until: leaseUntilIso })
    .eq("type", type)
    .eq("symbol", symbol)
    .eq("interval", interval)
    .or(`refreshing_until.is.null,refreshing_until.lt.${nowIso}`)
    .select("symbol")
    .maybeSingle();

  return Boolean(data);
}

export async function writeL2AndMaybePrune(
  supabaseAdmin: SupabaseClient,
  type: "klines" | "quote",
  symbol: string,
  interval: string,
  provider: string,
  payload: Record<string, unknown>,
  ttlSec: number,
): Promise<void> {
  const now = new Date();
  const expiresAt = new Date(now.getTime() + ttlSec * 1000).toISOString();

  await supabaseAdmin.from("market_data_cache").upsert({
    type,
    symbol,
    interval,
    provider,
    payload,
    expires_at: expiresAt,
    refreshing_until: null,
    updated_at: now.toISOString(),
  });

  // Probabilistic ~1-in-50 cleanup of stale entries older than 1 day
  if (Math.random() < 0.02) {
    const pruneCutoff = new Date(now.getTime() - 86_400_000).toISOString();
    await supabaseAdmin
      .from("market_data_cache")
      .delete()
      .lt("expires_at", pruneCutoff);
  }
}
