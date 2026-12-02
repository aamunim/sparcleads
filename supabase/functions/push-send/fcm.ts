// FCM HTTP v1 for push-send (spec §1.15 additions, §0.4 additions): OAuth access token from the
// service account (cached ≤55 min), one message per token, and the meaning of each answer.

export type ServiceAccount = { client_email: string; private_key: string; project_id: string };

export type Notice = {
  id: string;
  kind: string;
  title: string;
  body: string;
  data: Record<string, unknown>;
  urgent: boolean;
  tokens: string[];
  badge: number;
};

export type SendOutcome =
  | { kind: 'ok'; messageId: string }
  | { kind: 'bad_token'; error: string }
  | { kind: 'retry'; error: string }
  | { kind: 'error'; error: string };

const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';

export function parseServiceAccount(json: string | undefined): ServiceAccount | null {
  if (!json) return null;
  try {
    const sa = JSON.parse(json);
    if (sa.client_email && sa.private_key && sa.project_id) return sa as ServiceAccount;
  } catch {
    // fall through
  }
  return null;
}

function base64url(bytes: Uint8Array | string): string {
  const raw = typeof bytes === 'string' ? new TextEncoder().encode(bytes) : bytes;
  let s = '';
  for (const b of raw) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToDer(pem: string): Uint8Array<ArrayBuffer> {
  const b64 = pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const bin = atob(b64);
  const out = new Uint8Array(new ArrayBuffer(bin.length));
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export async function signJwt(sa: ServiceAccount, nowSeconds: number): Promise<string> {
  const header = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = base64url(JSON.stringify({
    iss: sa.client_email,
    scope: SCOPE,
    aud: TOKEN_URL,
    iat: nowSeconds,
    exp: nowSeconds + 3600,
  }));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToDer(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const input = `${header}.${claims}`;
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(input));
  return `${input}.${base64url(new Uint8Array(sig))}`;
}

let cached: { token: string; until: number } | null = null;

export function clearTokenCache() {
  cached = null;
}

export async function accessToken(
  sa: ServiceAccount,
  fetcher: typeof fetch,
  now: () => number,
): Promise<string> {
  const t = now();
  if (cached && cached.until > t) return cached.token;
  const assertion = await signJwt(sa, Math.floor(t / 1000));
  const res = await fetcher(TOKEN_URL, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) throw new Error(`token request failed: ${res.status}`);
  const json = await res.json();
  cached = { token: json.access_token, until: t + 55 * 60 * 1000 };
  return cached.token;
}

/** Android channel per kind (§1.15 §3.6 additions). */
export function channelFor(n: Notice): string {
  if (n.kind === 'security') return 'security';
  if (n.kind === 'app_update' || n.kind === 'export' || n.kind === 'billing') return 'system';
  return n.urgent ? 'urgent' : 'leads';
}

export function buildMessage(n: Notice, token: string) {
  return {
    message: {
      token,
      notification: { title: n.title, body: n.body },
      data: {
        notification_id: n.id,
        kind: n.kind,
        payload: JSON.stringify(n.data ?? {}),
      },
      android: {
        priority: 'HIGH',
        notification: { channel_id: channelFor(n), notification_count: n.badge },
      },
    },
  };
}

export async function sendOne(
  sa: ServiceAccount,
  bearer: string,
  n: Notice,
  token: string,
  fetcher: typeof fetch,
): Promise<SendOutcome> {
  let res: Response;
  try {
    res = await fetcher(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${bearer}`, 'content-type': 'application/json' },
      body: JSON.stringify(buildMessage(n, token)),
    });
  } catch (e) {
    return { kind: 'retry', error: String(e) };
  }
  if (res.ok) {
    const json = await res.json();
    return { kind: 'ok', messageId: json.name };
  }
  const text = await res.text();
  const status = /"status"\s*:\s*"([A-Z_]+)"/.exec(text)?.[1] ?? String(res.status);
  if (status === 'UNREGISTERED' || status === 'INVALID_ARGUMENT' || res.status === 404) {
    return { kind: 'bad_token', error: status };
  }
  if (res.status === 429 || res.status >= 500 || status === 'QUOTA_EXCEEDED') {
    return { kind: 'retry', error: status };
  }
  return { kind: 'error', error: status };
}
