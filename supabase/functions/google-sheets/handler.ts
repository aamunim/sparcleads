// google-sheets (D326): woken by private.sheets_kick() (pg_net, cron `google-sheets` and right after a change).
// It signs in as the platform's Google service account. An institution shares its sheet with that account's
// address, so nobody signs in to Google in the app. It answers at once and works in the background:
//  - "open": the title, the tabs and the header row, for the settings screen;
//  - "in":   the rows of a tab go to the database, which makes leads of the new ones;
//  - "out":  leads are written to the tab "Admission Tracker" and to nothing else.

import { type DbEnv, rpc } from '../_shared/billing/db.ts';

export type Env = DbEnv & { PLATFORM_GOOGLE_SHEETS_SA_JSON?: string; PUSH_SEND_SECRET?: string };
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};
export type Account = { client_email: string; private_key: string };
export type Work = {
  id: string;
  direction: 'in' | 'out';
  sheet_id: string;
  tab: string | null;
  do: 'open' | 'run';
};

export const OUT_TAB = 'Admission Tracker';
const API = 'https://sheets.googleapis.com/v4/spreadsheets';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';
const MAX_ROWS = 5000;
const MAX_OUT = 20_000;
const CHUNK = 500;
/** 50 columns (A to AX) are read. */
const LAST = 'AX';

const say = (e: unknown) => (e instanceof Error ? e.message : String(e)).slice(0, 280);

export function parseAccount(json: string | undefined): Account | null {
  try {
    const a = JSON.parse(json ?? '');
    return a.client_email && a.private_key ? a as Account : null;
  } catch {
    return null;
  }
}

function base64url(bytes: Uint8Array | string): string {
  const raw = typeof bytes === 'string' ? new TextEncoder().encode(bytes) : bytes;
  let s = '';
  for (const b of raw) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function accessToken(a: Account, deps: Deps): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const input = `${base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${
    base64url(JSON.stringify({
      iss: a.client_email,
      scope: 'https://www.googleapis.com/auth/spreadsheets',
      aud: TOKEN_URL,
      iat: now,
      exp: now + 3600,
    }))
  }`;
  const der = Uint8Array.from(
    atob(a.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')),
    (c) => c.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey(
    'pkcs8',
    der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(input));
  const res = await deps.fetch(TOKEN_URL, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${input}.${base64url(new Uint8Array(sig))}`,
    }),
    signal: AbortSignal.timeout(20_000),
  });
  const body = await res.json().catch(() => null);
  if (!res.ok || !body?.access_token) throw new Error('Google did not accept the platform key.');
  return body.access_token;
}

export type Call = (path: string, init?: { method: string; body?: unknown }) => Promise<
  Record<string, unknown>
>;

export function caller(deps: Deps, token: string, email: string): Call {
  return async (path, init) => {
    let res: Response;
    try {
      res = await deps.fetch(`${API}/${path}`, {
        method: init?.method ?? 'GET',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        ...(init?.body === undefined ? {} : { body: JSON.stringify(init.body) }),
        signal: AbortSignal.timeout(30_000),
      });
    } catch {
      throw new Error('Google could not be reached.');
    }
    const body = await res.json().catch(() => null);
    if (res.status === 403) throw new Error(`Share the sheet with ${email} as an editor.`);
    if (res.status === 404) throw new Error('Google does not know this sheet. Was it deleted?');
    if (!res.ok || !body) {
      throw new Error(`Google: ${String(body?.error?.message ?? res.status).slice(0, 200)}`);
    }
    return body;
  };
}

/** 'Tab name'!A1:B2 with the quotes of the name doubled, ready for a web address. */
export const range = (tab: string, cells: string) =>
  encodeURIComponent(`'${tab.replace(/'/g, "''")}'!${cells}`);

type Meta = { title: string; tabs: string[] };
async function meta(call: Call, id: string): Promise<Meta> {
  const m = await call(`${id}?fields=properties.title,sheets.properties.title`);
  return {
    title: String((m.properties as { title?: string })?.title ?? ''),
    tabs: (m.sheets as { properties: { title: string } }[] ?? []).map((s) => s.properties.title),
  };
}

async function values(call: Call, id: string, tab: string, cells: string): Promise<string[][]> {
  const v = await call(`${id}/values/${range(tab, cells)}?valueRenderOption=FORMATTED_VALUE`);
  return (v.values as unknown[][] ?? []).map((r) => r.map((c) => String(c ?? '')));
}

async function open(deps: Deps, call: Call, w: Work): Promise<void> {
  const m = await meta(call, w.sheet_id);
  const tabs = m.tabs.filter((t) => t !== OUT_TAB).slice(0, 50);
  let tab: string | null = null;
  let headers: string[] | null = null;
  if (w.direction === 'in') {
    tab = w.tab && tabs.includes(w.tab) ? w.tab : tabs[0] ?? null;
    if (!tab) throw new Error('This sheet has no tab to read.');
    headers = (await values(call, w.sheet_id, tab, `A1:${LAST}1`))[0] ?? [];
  }
  await rpc(deps.env, deps.fetch, 'sheet_opened', {
    p_id: w.id,
    p_title: m.title,
    p_tabs: tabs,
    p_tab: tab,
    p_headers: headers,
  });
}

type In = { new: number; again: number; waiting: number; more?: boolean; stop?: boolean };
async function readIn(deps: Deps, call: Call, w: Work): Promise<void> {
  const all = await values(call, w.sheet_id, w.tab!, `A1:${LAST}${MAX_ROWS + 2}`);
  const [headers = [], ...rows] = all;
  if (rows.length > MAX_ROWS) {
    throw new Error('The tab has more than 5,000 rows. Move the old ones to another tab.');
  }
  let count = 0;
  let waiting = 0;
  let more = false;
  for (let i = 0; i < Math.max(rows.length, 1) && !more; i += CHUNK) {
    const r = await rpc<In>(deps.env, deps.fetch, 'sheet_rows_in', {
      p_id: w.id,
      p_headers: headers,
      p_rows: rows.slice(i, i + CHUNK),
    });
    if (r.stop) return;
    count += r.new + r.again;
    waiting += r.waiting;
    more = !!r.more;
  }
  await rpc(deps.env, deps.fetch, 'sheet_done', {
    p_id: w.id,
    p_count: count,
    p_waiting: waiting,
    p_more: more,
  });
}

export const HEADERS: Record<string, string> = {
  name: 'Name',
  phone: 'Phone',
  whatsapp: 'WhatsApp',
  whatsapp_username: 'WhatsApp username',
  alt_phone: 'Second phone',
  email: 'Email',
  area: 'Area',
  guardian_name: 'Guardian',
  guardian_phone: 'Guardian phone',
  guardian_relation: 'Guardian relation',
  courses: 'Programs',
  stage: 'Stage',
  rating: 'Rating',
  source: 'Source',
  campaign: 'Campaign',
  referred_by: 'Referred by',
  lead_type: 'Type',
  tags: 'Tags',
  assigned_to: 'Assigned to',
  created_at: 'Added',
  created_by: 'Added by',
  next_follow_up: 'Next call',
  last_contact: 'Last contact',
  visit: 'Visit',
  score: 'Score',
  notes: 'Notes',
};

async function writeOut(deps: Deps, call: Call, w: Work): Promise<void> {
  // read everything first: a mistake must not leave an empty sheet
  const columns = await rpc<string[]>(deps.env, deps.fetch, 'sheet_columns_of', { p_id: w.id });
  const rows: string[][] = [];
  while (rows.length < MAX_OUT) {
    const page = await rpc<string[][] | null>(deps.env, deps.fetch, 'sheet_rows_out', {
      p_id: w.id,
      p_offset: rows.length,
    });
    if (page === null) return;
    rows.push(...page);
    if (page.length < 1000) break;
  }
  const m = await meta(call, w.sheet_id);
  if (!m.tabs.includes(OUT_TAB)) {
    await call(`${w.sheet_id}:batchUpdate`, {
      method: 'POST',
      body: { requests: [{ addSheet: { properties: { title: OUT_TAB } } }] },
    });
  }
  await call(`${w.sheet_id}/values/${range(OUT_TAB, 'A:AZ')}:clear`, { method: 'POST', body: {} });
  const table = [columns.map((c) => HEADERS[c] ?? c), ...rows];
  for (let i = 0; i < table.length; i += 2000) {
    // RAW: a name that starts with "=" stays text and never becomes a formula
    // append adds rows to the grid when there are more than it has
    await call(
      `${w.sheet_id}/values/${
        range(OUT_TAB, 'A1')
      }:append?valueInputOption=RAW&insertDataOption=OVERWRITE`,
      { method: 'POST', body: { values: table.slice(i, i + 2000) } },
    );
  }
  await rpc(deps.env, deps.fetch, 'sheet_done', { p_id: w.id, p_count: rows.length });
}

export async function run(deps: Deps, call: Call, w: Work): Promise<void> {
  try {
    if (w.do === 'open') await open(deps, call, w);
    else if (w.direction === 'in') await readIn(deps, call, w);
    else await writeOut(deps, call, w);
  } catch (e) {
    console.error('google-sheets', w.direction, w.do, say(e));
    await rpc(deps.env, deps.fetch, 'sheet_done', { p_id: w.id, p_count: 0, p_error: say(e) });
  }
}

export async function work(deps: Deps, account: Account): Promise<void> {
  try {
    const list = await rpc<Work[]>(deps.env, deps.fetch, 'sheets_claim', {
      p_email: account.client_email,
    });
    if (!list.length) return;
    const call = caller(deps, await accessToken(account, deps), account.client_email);
    for (const w of list) {
      await run(deps, call, w).catch((e) => console.error('google-sheets', say(e)));
    }
  } catch (e) {
    console.error('google-sheets work', say(e));
  }
}

function same(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export function handle(req: Request, deps: Deps): Response {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || !same(req.headers.get('x-worker-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }
  const account = parseAccount(deps.env.PLATFORM_GOOGLE_SHEETS_SA_JSON);
  if (!account) return new Response('no key', { status: 200 });
  deps.defer(work(deps, account));
  return new Response('working', { status: 202 });
}
