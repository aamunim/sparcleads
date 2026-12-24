// media-worker (D370): woken by private.media_kick() (pg_net, cron `media-worker` and right after a voice note
// arrives). It answers at once and works in the background:
//  - voice notes that wait for a transcript go to ElevenLabs with the platform's key; the text comes back with times;
//  - audio that nothing points to any more is removed from Storage.
// Neither the audio nor the text is ever logged.

import { type DbEnv, rpc } from '../_shared/billing/db.ts';

export type Env = DbEnv & {
  PLATFORM_ELEVENLABS_KEY?: string;
  /** "true" on an ElevenLabs Enterprise account: nothing of the request is kept there. */
  PLATFORM_ELEVENLABS_ZERO_RETENTION?: string;
  PUSH_SEND_SECRET?: string;
};
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};
type Note = { id: string; path: string; mime: string };
export type Word = { text: string; start?: number; end?: number; type?: string };
export type Segment = { s: number; e: number; t: string };

const BUCKET = 'lead-media';
const API = 'https://api.elevenlabs.io/v1/speech-to-text';
const MODEL = 'scribe_v2';
const LINE = 90;
const PAUSE = 1;
/** Rounds of work after one wake-up; the cron comes back for the rest. */
const ROUNDS = 4;

const say = (e: unknown) => (e instanceof Error ? e.message : String(e)).slice(0, 280);
const tenth = (n: number) => Math.round(n * 10) / 10;

/** Lines for the page: a new one after a sentence, a pause or about 90 letters. */
export function segments(words: Word[]): Segment[] {
  const out: Segment[] = [];
  let now: Segment | null = null;
  for (const w of words) {
    if (w.type === 'audio_event' || !w.text) continue;
    if (w.type === 'spacing') {
      if (now) now.t += ' ';
      continue;
    }
    const start: number = w.start ?? now?.e ?? 0;
    if (now && (start - now.e > PAUSE || now.t.length + w.text.length > LINE)) {
      out.push(now);
      now = null;
    }
    now ??= { s: start, e: start, t: '' };
    now.t += w.text;
    now.e = w.end ?? start;
    if (/[।?!.]$/.test(w.text)) {
      out.push(now);
      now = null;
    }
  }
  if (now) out.push(now);
  return out.map((x) => ({
    s: tenth(x.s),
    e: tenth(x.e),
    t: x.t.replace(/\s+/g, ' ').trim(),
  })).filter((x) => x.t);
}

class Refused extends Error {}

const service = (env: Env) => ({
  apikey: env.SUPABASE_SERVICE_ROLE_KEY ?? '',
  authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
});

async function transcribe(deps: Deps, n: Note) {
  const file = await deps.fetch(`${deps.env.SUPABASE_URL}/storage/v1/object/${BUCKET}/${n.path}`, {
    headers: service(deps.env),
    signal: AbortSignal.timeout(60_000),
  });
  if (!file.ok) {
    await file.body?.cancel();
    if (file.status === 404 || file.status === 400) throw new Refused('The audio is not there.');
    throw new Error(`Storage answered ${file.status}.`);
  }
  const form = new FormData();
  form.append('model_id', MODEL);
  form.append('timestamps_granularity', 'word');
  form.append('tag_audio_events', 'false');
  form.append('file', new Blob([await file.arrayBuffer()], { type: n.mime }), 'note.m4a');
  const keep = deps.env.PLATFORM_ELEVENLABS_ZERO_RETENTION === 'true'
    ? '?enable_logging=false'
    : '';
  const res = await deps.fetch(API + keep, {
    method: 'POST',
    headers: { 'xi-api-key': deps.env.PLATFORM_ELEVENLABS_KEY ?? '' },
    body: form,
    signal: AbortSignal.timeout(120_000),
  });
  const body = await res.json().catch(() => null);
  if (!res.ok) {
    const text = `ElevenLabs answered ${res.status}.`;
    // the audio itself is not accepted: the next try would end the same way
    throw res.status === 400 || res.status === 422 ? new Refused(text) : new Error(text);
  }
  if (typeof body?.text !== 'string') throw new Error('ElevenLabs sent no text.');
  const words = Array.isArray(body.words) ? body.words as Word[] : [];
  const length = Number(body.audio_duration_secs) || words.at(-1)?.end;
  return {
    text: body.text.trim() as string,
    lines: segments(words),
    seconds: length ? Math.ceil(length) : null,
  };
}

async function note(deps: Deps, n: Note): Promise<void> {
  let args: Record<string, unknown>;
  try {
    const r = await transcribe(deps, n);
    args = { p_id: n.id, p_text: r.text, p_segments: r.lines, p_seconds: r.seconds };
  } catch (e) {
    console.error('media-worker transcript', say(e));
    args = { p_id: n.id, p_text: null, p_error: say(e), p_again: !(e instanceof Refused) };
  }
  await rpc(deps.env, deps.fetch, 'media_worker_done', args);
}

async function sweep(deps: Deps, paths: string[]): Promise<void> {
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/storage/v1/object/${BUCKET}`, {
    method: 'DELETE',
    headers: { ...service(deps.env), 'content-type': 'application/json' },
    body: JSON.stringify({ prefixes: paths }),
  });
  await res.body?.cancel();
  if (!res.ok) throw new Error(`Storage answered ${res.status}.`);
  await rpc(deps.env, deps.fetch, 'media_worker_trashed', { p_paths: paths });
}

export async function work(deps: Deps): Promise<void> {
  try {
    for (let i = 0; i < ROUNDS; i++) {
      const w = await rpc<{ trash: string[]; notes: Note[] }>(
        deps.env,
        deps.fetch,
        'media_worker_claim',
        { p_has_key: !!deps.env.PLATFORM_ELEVENLABS_KEY },
      );
      if (!w.trash.length && !w.notes.length) return;
      const jobs = w.notes.map((n) => note(deps, n));
      if (w.trash.length) jobs.push(sweep(deps, w.trash));
      for (const r of await Promise.allSettled(jobs)) {
        if (r.status === 'rejected') console.error('media-worker', say(r.reason));
      }
    }
  } catch (e) {
    console.error('media-worker work', say(e));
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
  deps.defer(work(deps));
  return new Response('working', { status: 202 });
}
