// drive (D371, D372): an institution's own Google Drive for the files of its leads.
//   GET  /connect?state=…   the app opens this in the browser; goes on to Google's sign-in
//   GET  /callback          Google sends the browser back; shows a six-digit code to type in the app
//   GET  /file?id=…         a file of a lead, for a person who may open it (their own sign-in is checked)
//   POST /work              woken by private.drive_kick() with the shared secret
// Answers are plain text: Supabase does not serve HTML from functions. Tokens and file names are never logged.

import { type DbEnv, DbError, rpc } from '../_shared/billing/db.ts';
import * as google from './google.ts';

export type Env = DbEnv & google.Keys & { PUSH_SEND_SECRET?: string; SUPABASE_ANON_KEY?: string };
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};
type File = {
  id: string;
  path: string;
  name: string;
  mime: string;
  size: number;
  /** True when it was tried before, so it may already be there. */
  again: boolean;
  paper: string | null;
  lead: string;
  lead_name: string;
  lead_folder: string | null;
  papers_folder: string | null;
};
type Work = {
  id: string;
  do: 'check' | 'remove' | 'files';
  token: string;
  folder: string | null;
  folder_name: string;
  revoke: boolean;
  files?: File[];
  bin?: string[];
};
type Folders = { lead?: string; papers?: string };

const BUCKET = 'lead-media';
/** Rounds of work after one wake-up; the cron comes back for the rest. */
const ROUNDS = 6;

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

const service = (env: Env) => ({
  apikey: env.SUPABASE_SERVICE_ROLE_KEY ?? '',
  authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
});

const fromStorage = (deps: Deps, path: string) =>
  deps.fetch(`${deps.env.SUPABASE_URL}/storage/v1/object/${BUCKET}/${path}`, {
    headers: service(deps.env),
    signal: AbortSignal.timeout(120_000),
  });

/** "SSC marksheet.jpg" for a paper, else the name it came with. */
export function driveName(f: { name: string; paper: string | null }): string {
  const dot = f.name.lastIndexOf('.');
  const ext = dot > 0 && f.name.length - dot <= 6 ? f.name.slice(dot) : '';
  return f.paper ? f.paper + ext : f.name;
}

async function saveFile(
  deps: Deps,
  access: string,
  root: string,
  f: File,
  made: Folders,
): Promise<string> {
  if (f.again) {
    const there = await google.findOurs(deps.fetch, access, f.id);
    if (there) return there;
  }
  made.lead ??= f.lead_folder ?? await google.makeFolder(deps.fetch, access, f.lead_name, root);
  if (f.paper) {
    made.papers ??= f.papers_folder ??
      await google.makeFolder(deps.fetch, access, 'Papers', made.lead);
  }
  const res = await fromStorage(deps, f.path);
  if (!res.ok || !res.body) {
    await res.body?.cancel();
    throw new Error(`Storage answered ${res.status}.`);
  }
  return await google.upload(deps.fetch, access, {
    key: f.id,
    name: driveName(f),
    mime: f.mime,
    size: f.size,
    parent: f.paper ? made.papers! : made.lead,
  }, res.body);
}

/** One after the other, so a lead's folder is made once. Stops when nothing more can go to this Drive. */
async function runFiles(deps: Deps, w: Work): Promise<void> {
  const access = await google.fromRefresh(deps.fetch, deps.env, w.token);
  const made = new Map<string, Folders>();
  let stop: google.GoogleError | null = null;
  for (const f of w.files ?? []) {
    const folders = made.get(f.lead) ?? {};
    made.set(f.lead, folders);
    let args: Record<string, unknown>;
    if (stop) {
      args = { p_error: say(stop), p_problem: stop.problem };
    } else {
      try {
        if (!w.folder) throw new google.GoogleError('The folder is missing.', 'gone');
        args = { p_file: await saveFile(deps, access, w.folder, f, folders), p_folders: folders };
      } catch (e) {
        console.error('drive file', say(e));
        const problem = e instanceof google.GoogleError ? e.problem : null;
        if (problem) stop = e as google.GoogleError;
        args = { p_folders: problem ? null : folders, p_error: say(e), p_problem: problem };
      }
    }
    await rpc(deps.env, deps.fetch, 'drive_file_done', { p_id: f.id, ...args });
  }
  if (stop && stop.problem !== 'gone') throw stop;
  const binned: string[] = [];
  for (const id of w.bin ?? []) {
    try {
      await google.bin(deps.fetch, access, id);
      binned.push(id);
    } catch (e) {
      console.error('drive bin', say(e));
    }
  }
  if (binned.length) {
    await rpc(deps.env, deps.fetch, 'drive_trashed', { p_id: w.id, p_files: binned });
  }
}

/** The person's own sign-in decides (as the database sees them); only then the file is read. */
async function file(req: Request, url: URL, deps: Deps): Promise<Response> {
  const id = url.searchParams.get('id') ?? '';
  const sign = req.headers.get('authorization') ?? '';
  const none = () => text(404, 'File not found, or you may not open it.');
  if (!/^[0-9a-f-]{36}$/.test(id) || !sign) return none();
  const asked = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/lead_file_open`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_ANON_KEY ?? req.headers.get('apikey') ?? '',
      authorization: sign,
      'content-type': 'application/json',
    },
    body: JSON.stringify({ p_id: id }),
  });
  const seen = await asked.json().catch(() => null) as { id?: string; mime?: string } | null;
  if (!asked.ok || seen?.id !== id) {
    return asked.status === 401 ? text(401, 'unauthorized') : none();
  }
  type Where = { path: string | null; file: string | null; tenant: string; token: string | null };
  const w = await rpc<Where | null>(deps.env, deps.fetch, 'drive_file_where', { p_id: id });
  if (!w) return none();
  let res: Response;
  if (w.path) {
    res = await fromStorage(deps, w.path);
    if (!res.ok) {
      await res.body?.cancel();
      return none();
    }
  } else if (w.token && w.file) {
    try {
      res = await google.read(
        deps.fetch,
        await google.fromRefresh(deps.fetch, deps.env, w.token),
        w.file,
      );
    } catch (e) {
      console.error('drive read', say(e));
      const problem = e instanceof google.GoogleError ? e.problem : null;
      if (problem === 'auth') {
        await rpc(deps.env, deps.fetch, 'drive_done', {
          p_id: w.tenant,
          p_do: 'files',
          p_error: say(e),
          p_problem: 'auth',
        });
        return text(409, 'Google Drive was disconnected. An admin must connect it again.');
      }
      if (problem === 'gone') return text(410, 'This file is no longer in Google Drive.');
      return text(502, 'Google Drive could not be reached. Try again.');
    }
  } else {
    return text(409, 'Google Drive was disconnected. An admin must connect it again.');
  }
  return new Response(res.body, {
    headers: {
      'content-type': seen.mime ?? 'application/octet-stream',
      'content-disposition': 'attachment',
      'cache-control': 'private, no-store',
      'x-content-type-options': 'nosniff',
    },
  });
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
    if (w.do === 'files') {
      await runFiles(deps, w);
      await done();
      return;
    }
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
    for (let i = 0; i < ROUNDS; i++) {
      const list = await rpc<Work[]>(deps.env, deps.fetch, 'drive_claim', {});
      if (!list.length) return;
      for (const r of await Promise.allSettled(list.map((w) => runDrive(deps, w)))) {
        if (r.status === 'rejected') console.error('drive', say(r.reason));
      }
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
  if (path === 'file' && req.method === 'GET') return await file(req, url, deps);
  return text(404, 'not found');
}
