// facebook-leads (D325): leads from Facebook Lead Ads.
//   GET  /connect?state=…   the app opens this in the browser; goes on to Facebook's sign-in
//   GET  /callback          Facebook sends the browser back; shows a six-digit code to type in the app
//   GET  /webhook           Facebook checks the address once (hub.challenge)
//   POST /webhook           "a lead came in" (signed with the app secret); only its number is kept
//   POST /work              woken by private.fb_kick() with the shared secret; fetches the leads
// Answers are plain text: Supabase does not serve HTML from functions.

import { type DbEnv, DbError, rpc } from '../_shared/billing/db.ts';

export type Env = DbEnv & {
  PLATFORM_META_APP_ID?: string;
  PLATFORM_META_APP_SECRET?: string;
  PLATFORM_META_VERIFY_TOKEN?: string;
  PLATFORM_META_GRAPH_VERSION?: string;
  PUSH_SEND_SECRET?: string;
};
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};

const SCOPES = [
  'pages_show_list',
  'pages_read_engagement',
  'pages_manage_metadata',
  'pages_manage_ads',
  'leads_retrieval',
];
const LEAD_FIELDS = 'id,created_time,form_id,campaign_name,ad_name,field_data';
const MISSED_DAYS = 90;
const MAX_PAGES = 40;
const MAX_BODY = 512 * 1024;

export class GraphError extends Error {
  /** auth: the sign-in no longer works, so the Page has to be connected again. */
  constructor(message: string, readonly auth = false) {
    super(message);
  }
}

const version = (env: Env) => env.PLATFORM_META_GRAPH_VERSION || 'v24.0';
const say = (e: unknown) => (e instanceof Error ? e.message : String(e)).slice(0, 250);
const text = (status: number, body: string) =>
  new Response(body, {
    status,
    headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' },
  });

async function hmac(secret: string, body: Uint8Array): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, body as BufferSource));
  return [...mac].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function same(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function graph(
  deps: Deps,
  path: string,
  params: Record<string, string>,
  opts: { token?: string; method?: string } = {},
): Promise<Record<string, unknown>> {
  const q = new URLSearchParams(params);
  const headers: Record<string, string> = {};
  if (opts.token) {
    headers.authorization = `Bearer ${opts.token}`;
    q.set(
      'appsecret_proof',
      await hmac(deps.env.PLATFORM_META_APP_SECRET!, new TextEncoder().encode(opts.token)),
    );
  }
  let res: Response;
  try {
    res = await deps.fetch(`https://graph.facebook.com/${version(deps.env)}/${path}?${q}`, {
      method: opts.method ?? 'GET',
      headers,
      signal: AbortSignal.timeout(20_000),
    });
  } catch {
    // the error text of fetch can hold the address, and the address holds secrets
    throw new GraphError('Facebook could not be reached.');
  }
  const body = await res.json().catch(() => null) as Record<string, unknown> | null;
  const err = body?.error as { message?: string; code?: number } | undefined;
  if (!res.ok || err || !body) {
    const code = Number(err?.code ?? 0);
    const auth = code === 190 || code === 10 || (code >= 200 && code < 300);
    throw new GraphError(`Facebook: ${String(err?.message ?? res.status).slice(0, 200)}`, auth);
  }
  return body;
}

const callbackUrl = (env: Env) => `${env.SUPABASE_URL}/functions/v1/facebook-leads/callback`;

async function connect(url: URL, deps: Deps): Promise<Response> {
  const state = url.searchParams.get('state') ?? '';
  const ok = /^[0-9a-f]{64}$/.test(state) &&
    await rpc<boolean>(deps.env, deps.fetch, 'facebook_connect_open', { p_state: state });
  if (!ok) return text(410, EXPIRED);
  const q = new URLSearchParams({
    client_id: deps.env.PLATFORM_META_APP_ID!,
    redirect_uri: callbackUrl(deps.env),
    state,
    scope: SCOPES.join(','),
    response_type: 'code',
  });
  return new Response(null, {
    status: 302,
    headers: {
      location: `https://www.facebook.com/${version(deps.env)}/dialog/oauth?${q}`,
      'cache-control': 'no-store',
      'referrer-policy': 'no-referrer',
    },
  });
}

const EXPIRED =
  'এই লিংকের মেয়াদ শেষ। অ্যাপ থেকে আবার শুরু করুন।\nThis link has expired. Start again from the app.';

async function callback(url: URL, deps: Deps): Promise<Response> {
  const code = url.searchParams.get('code');
  const state = url.searchParams.get('state') ?? '';
  if (!code || !/^[0-9a-f]{64}$/.test(state)) {
    return text(
      400,
      'ফেসবুকে অনুমতি দেওয়া হয়নি। অ্যাপ থেকে আবার শুরু করুন।\nFacebook was not allowed. Start again from the app.',
    );
  }
  try {
    const app = {
      client_id: deps.env.PLATFORM_META_APP_ID!,
      client_secret: deps.env.PLATFORM_META_APP_SECRET!,
    };
    const short = await graph(deps, 'oauth/access_token', {
      ...app,
      redirect_uri: callbackUrl(deps.env),
      code,
    });
    // Page tokens made from a long-lived sign-in have no end date
    const long = await graph(deps, 'oauth/access_token', {
      ...app,
      grant_type: 'fb_exchange_token',
      fb_exchange_token: String(short.access_token),
    });
    const list = await graph(
      deps,
      'me/accounts',
      { fields: 'id,name,access_token', limit: '100' },
      {
        token: String(long.access_token),
      },
    );
    const pages = (list.data as Record<string, unknown>[] ?? [])
      .filter((p) => p.id && p.access_token)
      .map((p) => ({ id: String(p.id), name: String(p.name ?? p.id), token: p.access_token }));
    if (!pages.length) {
      return text(
        200,
        'কোনো পেজ পাওয়া যায়নি। যে অ্যাকাউন্ট পেজের অ্যাডমিন, সেটা দিয়ে আবার চেষ্টা করুন।\nNo Page found. Try again with the account that manages the Page.',
      );
    }
    const pin = await rpc<string>(deps.env, deps.fetch, 'facebook_connect_back', {
      p_state: state,
      p_pages: pages,
    });
    return text(
      200,
      `কোড: ${pin}\n\nঅ্যাপে ফিরে গিয়ে এই কোডটা লিখুন। আপনি নিজে অ্যাপ থেকে শুরু না করে থাকলে কোডটা কাউকে দেবেন না।\n\n` +
        `Code: ${pin}\n\nGo back to the app and type this code. If you did not start this in the app yourself, do not give the code to anyone.`,
    );
  } catch (e) {
    if (e instanceof DbError && e.code === 'P0002') return text(410, EXPIRED);
    console.error('facebook-leads callback', say(e));
    return text(502, 'কাজ হয়নি। অ্যাপ থেকে আবার চেষ্টা করুন।\nIt did not work. Try again from the app.');
  }
}

export type LeadEvent = { page_id: string; form_id: string | null; leadgen_id: string };

export function eventsOf(body: unknown): LeadEvent[] {
  const b = body as {
    object?: string;
    entry?: { changes?: { field?: string; value?: Record<string, unknown> }[] }[];
  };
  if (b?.object !== 'page' || !Array.isArray(b.entry)) return [];
  return b.entry.flatMap((e) => Array.isArray(e?.changes) ? e.changes : [])
    .filter((c) => c?.field === 'leadgen' && c.value?.leadgen_id && c.value?.page_id)
    .map(({ value }) => ({
      page_id: String(value!.page_id),
      form_id: value!.form_id ? String(value!.form_id) : null,
      leadgen_id: String(value!.leadgen_id),
    }));
}

async function webhook(req: Request, url: URL, deps: Deps): Promise<Response> {
  if (req.method === 'GET') {
    const want = deps.env.PLATFORM_META_VERIFY_TOKEN ?? '';
    const ok = want && url.searchParams.get('hub.mode') === 'subscribe' &&
      same(url.searchParams.get('hub.verify_token') ?? '', want);
    return ok ? text(200, url.searchParams.get('hub.challenge') ?? '') : text(403, 'forbidden');
  }
  const raw = new Uint8Array(await req.arrayBuffer());
  if (raw.length > MAX_BODY) return text(413, 'too large');
  const sign = `sha256=${await hmac(deps.env.PLATFORM_META_APP_SECRET!, raw)}`;
  if (!same(req.headers.get('x-hub-signature-256') ?? '', sign)) return text(401, 'bad signature');
  let events: LeadEvent[];
  try {
    events = eventsOf(JSON.parse(new TextDecoder().decode(raw)));
  } catch {
    return text(400, 'not json');
  }
  // an error here makes Facebook send it again later, which is what we want
  if (events.length) {
    await rpc(deps.env, deps.fetch, 'facebook_events', { p_events: events });
  }
  return text(200, 'ok');
}

type PageWork = { page_id: string; token: string; todo: string[] };
type LeadWork = { leadgen_id: string; page_id: string; token: string };

async function forms(deps: Deps, p: PageWork): Promise<unknown[]> {
  const out: Record<string, unknown>[] = [];
  let after = '';
  for (let i = 0; i < 5; i++) {
    const r = await graph(deps, `${p.page_id}/leadgen_forms`, {
      fields: 'id,name,questions',
      limit: '50',
      ...(after ? { after } : {}),
    }, { token: p.token });
    out.push(...(r.data as Record<string, unknown>[] ?? []));
    const paging = r.paging as { next?: string; cursors?: { after?: string } } | undefined;
    after = paging?.next ? paging.cursors?.after ?? '' : '';
    if (!after) break;
  }
  return out.map((f) => ({
    id: String(f.id),
    name: f.name,
    questions: (f.questions as Record<string, unknown>[] ?? []).map((q) => ({
      key: q.key,
      label: q.label,
      type: q.type,
    })),
  }));
}

async function missed(deps: Deps, p: PageWork): Promise<void> {
  const since = Math.floor(Date.now() / 1000) - MISSED_DAYS * 86_400;
  let asked = 0;
  for (const f of await forms(deps, p) as { id: string }[]) {
    let after = '';
    do {
      if (++asked > MAX_PAGES) return;
      const r = await graph(deps, `${f.id}/leads`, {
        fields: LEAD_FIELDS,
        limit: '100',
        filtering: JSON.stringify([{
          field: 'time_created',
          operator: 'GREATER_THAN',
          value: since,
        }]),
        ...(after ? { after } : {}),
      }, { token: p.token });
      for (const lead of r.data as Record<string, unknown>[] ?? []) {
        await saveLead(deps, p.page_id, { form_id: f.id, ...lead });
      }
      const paging = r.paging as { next?: string; cursors?: { after?: string } } | undefined;
      after = paging?.next ? paging.cursors?.after ?? '' : '';
    } while (after);
  }
}

const saveLead = (deps: Deps, page: string, lead: Record<string, unknown>) =>
  rpc<string>(deps.env, deps.fetch, 'facebook_lead_save', { p_page: page, p_lead: lead });

export async function runPage(deps: Deps, p: PageWork): Promise<void> {
  for (const what of p.todo) {
    const done = (extra: Record<string, unknown> = {}) =>
      rpc(deps.env, deps.fetch, 'facebook_page_done', { p_page: p.page_id, p_do: what, ...extra });
    try {
      if (what === 'subscribe') {
        await graph(deps, `${p.page_id}/subscribed_apps`, { subscribed_fields: 'leadgen' }, {
          token: p.token,
          method: 'POST',
        });
        await done();
      } else if (what === 'forms') {
        await done({ p_forms: await forms(deps, p) });
      } else if (what === 'missed') {
        await missed(deps, p);
        await done();
      } else if (what === 'remove') {
        await graph(deps, `${p.page_id}/subscribed_apps`, {}, { token: p.token, method: 'DELETE' })
          .catch((e) => console.error('facebook-leads remove', say(e)));
        await done();
      }
    } catch (e) {
      await done({ p_error: say(e), p_auth: e instanceof GraphError && e.auth });
      return;
    }
  }
}

export async function runLead(deps: Deps, l: LeadWork): Promise<void> {
  try {
    const lead = await graph(deps, l.leadgen_id, { fields: LEAD_FIELDS }, { token: l.token });
    await saveLead(deps, l.page_id, { ...lead, id: l.leadgen_id });
  } catch (e) {
    await rpc(deps.env, deps.fetch, 'facebook_lead_failed', {
      p_leadgen: l.leadgen_id,
      p_error: say(e),
      p_auth: e instanceof GraphError && e.auth,
    });
  }
}

export async function work(deps: Deps): Promise<void> {
  try {
    const w = await rpc<{ pages: PageWork[]; leads: LeadWork[] }>(
      deps.env,
      deps.fetch,
      'facebook_claim',
      {},
    );
    // leads first: people are waiting for a call
    for (const l of w.leads) {
      await runLead(deps, l).catch((e) => console.error('facebook-leads lead', say(e)));
    }
    for (const p of w.pages) {
      await runPage(deps, p).catch((e) => console.error('facebook-leads page', say(e)));
    }
  } catch (e) {
    console.error('facebook-leads work', say(e));
  }
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  const url = new URL(req.url);
  const path = url.pathname.split('/').filter(Boolean).pop() ?? '';
  const { env } = deps;
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return text(500, 'not configured');
  if (path === 'work' && req.method === 'POST') {
    const secret = env.PUSH_SEND_SECRET ?? '';
    if (!secret || !same(req.headers.get('x-worker-secret') ?? '', secret)) {
      return text(401, 'unauthorized');
    }
    if (!env.PLATFORM_META_APP_SECRET) return text(200, 'no keys');
    deps.defer(work(deps));
    return text(202, 'working');
  }
  if (!env.PLATFORM_META_APP_ID || !env.PLATFORM_META_APP_SECRET) {
    return text(
      503,
      'ফেসবুক এখনো চালু হয়নি।\nFacebook leads are not switched on yet.',
    );
  }
  if (path === 'connect' && req.method === 'GET') return await connect(url, deps);
  if (path === 'callback' && req.method === 'GET') return await callback(url, deps);
  if (path === 'webhook' && (req.method === 'GET' || req.method === 'POST')) {
    return await webhook(req, url, deps);
  }
  return text(404, 'not found');
}
