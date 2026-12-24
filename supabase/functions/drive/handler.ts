// drive (D371): an institution's own Google Drive for the files of its leads.
//   GET  /connect?state=…   the app opens this in the browser; goes on to Google's sign-in
//   GET  /callback          Google sends the browser back; shows a six-digit code to type in the app
//   POST /work              woken by private.drive_kick() with the shared secret
// Answers are plain text: Supabase does not serve HTML from functions. Tokens and file names are never logged.

import { type DbEnv, DbError, rpc } from '../_shared/billing/db.ts';
import * as google from './google.ts';

export type Env = DbEnv & google.Keys & { PUSH_SEND_SECRET?: string };
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};
type Work = {
  id: string;
  do: 'check' | 'remove';
  token: string;
  folder: string | null;
  folder_name: string;
  revoke: boolean;
};

const say = (e: unknown) => (e instanceof Error ? e.message : String(e)).slice(0, 250);
const text = (status: number, body: string) =>
  new Response(body, {
    status,
    headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' },
  });

function same(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const STATE = /^[0-9a-f]{64}$/;
const EXPIRED =
  'এই লিংকের মেয়াদ শেষ। অ্যাপ থেকে আবার শুরু করুন।\nThis link has expired. Start again from the app.';
const REFUSED =
  'গুগল ড্রাইভে অনুমতি দেওয়া হয়নি। অ্যাপ থেকে আবার শুরু করুন, আর গুগলের পাতায় ড্রাইভের ঘরে টিক দিন।\n' +
  'Google Drive was not allowed. Start again from the app, and tick the Drive box on the page of Google.';
const backUrl = (env: Env) => `${env.SUPABASE_URL}/functions/v1/drive/callback`;

async function connect(url: URL, deps: Deps): Promise<Response> {
  const state = url.searchParams.get('state') ?? '';
  const ok = STATE.test(state) &&
    await rpc<boolean>(deps.env, deps.fetch, 'drive_connect_open', { p_state: state });
  if (!ok) return text(410, EXPIRED);
  return new Response(null, {
    status: 302,
    headers: {
      location: google.consentUrl(deps.env, backUrl(deps.env), state),
      'cache-control': 'no-store',
      'referrer-policy': 'no-referrer',
    },
  });
}

async function callback(url: URL, deps: Deps): Promise<Response> {
  const code = url.searchParams.get('code');
  const state = url.searchParams.get('state') ?? '';
  if (!code || !STATE.test(state)) return text(400, REFUSED);
  try {
    const t = await google.fromCode(deps.fetch, deps.env, code, backUrl(deps.env));
    // people can leave the box of Drive empty and still go on
    if (!t.refresh || !t.scopes.includes(google.SCOPE)) return text(400, REFUSED);
    const who = await google.about(deps.fetch, t.access);
    const pin = await rpc<string>(deps.env, deps.fetch, 'drive_connect_back', {
      p_state: state,
      p_google: { account: who.account, email: who.email, token: t.refresh },
    });
    return text(
      200,
      `কোড: ${pin}\n\n${who.email}\n\nঅ্যাপে ফিরে গিয়ে এই কোডটা লিখুন। আপনি নিজে অ্যাপ থেকে শুরু না করে থাকলে কোডটা কাউকে দেবেন না।\n\n` +
        `Code: ${pin}\n\nGo back to the app and type this code. If you did not start this in the app yourself, do not give the code to anyone.`,
    );
  } catch (e) {
    if (e instanceof DbError && e.code === 'P0002') return text(410, EXPIRED);
    console.error('drive callback', say(e));
    return text(502, 'কাজ হয়নি। অ্যাপ থেকে আবার চেষ্টা করুন।\nIt did not work. Try again from the app.');
  }
}

export async function runDrive(deps: Deps, w: Work): Promise<void> {
  const done = (extra: Record<string, unknown> = {}) =>
    rpc(deps.env, deps.fetch, 'drive_done', { p_id: w.id, p_do: w.do, ...extra });
  if (w.do === 'remove') {
    if (w.revoke) {
      await google.revoke(deps.fetch, w.token)
        .catch((e) => console.error('drive revoke', say(e)));
    }
    await done();
    return;
  }
  try {
    const access = await google.fromRefresh(deps.fetch, deps.env, w.token);
    const who = await google.about(deps.fetch, access);
    if (who.full) throw new google.GoogleError('Google Drive is full.', 'full');
    const folder = w.folder && await google.folderThere(deps.fetch, access, w.folder)
      ? w.folder
      : await google.makeFolder(deps.fetch, access, w.folder_name);
    await done({ p_folder: folder, p_email: who.email });
  } catch (e) {
    const problem = e instanceof google.GoogleError ? e.problem : null;
    await done({ p_error: say(e), p_problem: problem === 'gone' ? null : problem });
  }
}

export async function work(deps: Deps): Promise<void> {
  try {
    const list = await rpc<Work[]>(deps.env, deps.fetch, 'drive_claim', {});
    for (const r of await Promise.allSettled(list.map((w) => runDrive(deps, w)))) {
      if (r.status === 'rejected') console.error('drive', say(r.reason));
    }
  } catch (e) {
    console.error('drive work', say(e));
  }
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  const url = new URL(req.url);
  const path = url.pathname.split('/').filter(Boolean).pop() ?? '';
  const { env } = deps;
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return text(500, 'not configured');
  const ready = !!env.GOOGLE_OAUTH_CLIENT_ID && !!env.GOOGLE_OAUTH_CLIENT_SECRET;
  if (path === 'work' && req.method === 'POST') {
    const secret = env.PUSH_SEND_SECRET ?? '';
    if (!secret || !same(req.headers.get('x-worker-secret') ?? '', secret)) {
      return text(401, 'unauthorized');
    }
    if (!ready) return text(200, 'no keys');
    deps.defer(work(deps));
    return text(202, 'working');
  }
  if (!ready) return text(503, 'গুগল ড্রাইভ এখনো চালু হয়নি।\nGoogle Drive is not switched on yet.');
  if (path === 'connect' && req.method === 'GET') return await connect(url, deps);
  if (path === 'callback' && req.method === 'GET') return await callback(url, deps);
  return text(404, 'not found');
}
