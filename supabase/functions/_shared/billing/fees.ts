// Applicants' payments (spec §3.18, D318) use the same adapters as the platform's own billing, but with
// the institution's merchant keys. They come from the database, for one request, and are never logged.

import { adapterFor, type GatewayAdapter, type GatewayEnv } from './gateway.ts';
import './all.ts';

const BASE: Record<string, { live: string; test: string }> = {
  bkash: {
    live: 'https://tokenized.pay.bka.sh/v1.2.0-beta',
    test: 'https://tokenized.sandbox.bka.sh/v1.2.0-beta',
  },
  nagad: {
    live: 'https://api.mynagad.com/api/dfs',
    test: 'https://sandbox-ssl.mynagad.com/api/dfs',
  },
  sslcommerz: {
    live: 'https://securepay.sslcommerz.com',
    test: 'https://sandbox.sslcommerz.com',
  },
};

/** An institution's keys under the names the adapters read: app_key → PLATFORM_BKASH_APP_KEY. */
export function feeEnv(
  gateway: string,
  live: boolean,
  keys: Record<string, unknown> | null | undefined,
): GatewayEnv {
  const name = gateway.toUpperCase();
  const env: GatewayEnv = {
    [`PLATFORM_${name}_BASE_URL`]: BASE[gateway]?.[live ? 'live' : 'test'],
  };
  for (const [k, v] of Object.entries(keys ?? {})) {
    if (typeof v === 'string') env[`PLATFORM_${name}_${k.toUpperCase()}`] = v;
  }
  return env;
}

export function feeAdapter(
  gateway: string,
  live: boolean,
  keys: Record<string, unknown> | null | undefined,
  fetcher: typeof fetch,
): GatewayAdapter | null {
  return adapterFor(gateway, feeEnv(gateway, live, keys), fetcher);
}
