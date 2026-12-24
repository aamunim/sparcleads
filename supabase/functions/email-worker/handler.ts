// email-worker: sends the emails the database cannot send by itself (D314): those of an SMTP account and
// those with files. Woken by private.email_kick() with the internal secret; it answers at once and works
// in the background. email_worker_claim gives the ready request, email_worker_done takes what came of it.

import { Buffer } from 'node:buffer';
import MailComposer from 'npm:nodemailer@6.10.1/lib/mail-composer/index.js';
import { pdf, type Table, xlsx } from './made.ts';
import { type Connect, sendSmtp, SmtpError } from './smtp.ts';

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
  // the platform's own sender (D380): an API key of Resend, SendGrid or Postmark, or a mail server
  PLATFORM_EMAIL_FROM?: string;
  PLATFORM_EMAIL_API_KEY?: string;
  PLATFORM_SMTP_HOST?: string;
  PLATFORM_SMTP_PORT?: string;
  PLATFORM_SMTP_USER?: string;
  PLATFORM_SMTP_PASSWORD?: string;
};
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  connect: Connect;
  now: () => number;
  defer: (work: Promise<unknown>) => void;
};

type FileRef =
  & { name: string; mime: string }
  & (
    | { bucket: string; path: string }
    | { make: 'xlsx' | 'pdf'; table: Table }
  );
type Mail = {
  from: { name: string; address: string };
  to: string;
  cc?: string;
  reply_to?: string;
  subject: string;
  text: string;
  html: string;
  unsubscribe?: string;
};
export type Job = {
  id: number;
  files: FileRef[];
  request:
    | { kind: 'smtp'; host: string; port: number; user: string; password: string; mail: Mail }
    | {
      kind: 'resend' | 'sendgrid' | 'postmark';
      url: string;
      headers: Record<string, string>;
      body: Record<string, unknown>;
    }
    | null;
};
type Result = { status: number; content: string; error?: string };
type Loaded = { name: string; mime: string; data: Uint8Array };

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const auth = (deps: Deps) => ({
  apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
  authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
});

async function rpc(deps: Deps, name: string, body: unknown): Promise<unknown> {
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { ...auth(deps), 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`${name} failed: ${res.status}`);
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

/** The file's bytes; null for one that could not be made (the email itself says the same in words, so it still goes). */
async function load(deps: Deps, f: FileRef): Promise<Loaded | null> {
  const { name, mime } = f;
  if ('make' in f) {
    try {
      return { name, mime, data: f.make === 'pdf' ? await pdf(f.table) : xlsx(f.table) };
    } catch (e) {
      console.error('email-worker', f.make, e instanceof Error ? e.message : 'failed');
      return null;
    }
  }
  const path = f.path.split('/').map(encodeURIComponent).join('/');
  const res = await deps.fetch(
    `${deps.env.SUPABASE_URL}/storage/v1/object/${f.bucket}/${path}`,
    { headers: auth(deps) },
  );
  if (!res.ok) throw new Error(`file ${res.status}`);
  return { name, mime, data: new Uint8Array(await res.arrayBuffer()) };
}

/** The files in the shape each email service wants. */
export function withFiles(
  kind: 'resend' | 'sendgrid' | 'postmark',
  body: Record<string, unknown>,
  files: Loaded[],
): Record<string, unknown> {
  if (!files.length) return body;
  const list = files.map((f) => {
    const content = Buffer.from(f.data).toString('base64');
    if (kind === 'postmark') return { Name: f.name, Content: content, ContentType: f.mime };
    if (kind === 'sendgrid') {
      return { content, filename: f.name, type: f.mime, disposition: 'attachment' };
    }
    return { filename: f.name, content };
  });
  return { ...body, [kind === 'postmark' ? 'Attachments' : 'attachments']: list };
}

/** The whole message as text, headers encoded by nodemailer. */
export async function compose(m: Mail, files: Loaded[]): Promise<string> {
  const mail = new MailComposer({
    from: m.from,
    to: m.to,
    cc: m.cc,
    replyTo: m.reply_to,
    subject: m.subject,
    text: m.text,
    html: m.html,
    headers: m.unsubscribe
      ? {
        'List-Unsubscribe': `<${m.unsubscribe}>`,
        'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click',
      }
      : {},
    attachments: files.map((f) => ({
      filename: f.name,
      contentType: f.mime,
      content: Buffer.from(f.data),
    })),
    // never let a text here make nodemailer read a file or a page
    disableFileAccess: true,
    disableUrlAccess: true,
  });
  return (await mail.compile().build()).toString('utf8');
}

/** Sends one email. The status is an HTTP one, so the database treats every way of sending alike. */
export async function send(deps: Deps, j: Job): Promise<Result> {
  const r = j.request;
  if (!r) return { status: 400, content: '', error: 'No email account in use.' };
  let files: Loaded[];
  try {
    files = (await Promise.all(j.files.map((f) => load(deps, f)))).filter((f) => f !== null);
  } catch {
    return { status: 400, content: '', error: 'An attached file could not be read.' };
  }
  if (r.kind === 'smtp') {
    try {
      const to = [r.mail.to, ...(r.mail.cc ? [r.mail.cc] : [])];
      const text = await sendSmtp(
        deps.connect,
        r,
        r.mail.from.address,
        to,
        await compose(r.mail, files),
      );
      return { status: 200, content: text.slice(0, 500) };
    } catch (e) {
      const s = e instanceof SmtpError ? e : new SmtpError(554, 'The email could not be made.');
      const text = s.message.slice(0, 250);
      if (s.auth) {
        return {
          status: 401,
          content: text,
          error: 'The mail server did not accept the user name or password.',
        };
      }
      // a full or busy server (4xx) and no answer are worth another try
      const later = s.code < 500;
      return { status: later ? 503 : 400, content: `${s.code} ${text}`, error: text };
    }
  }
  try {
    const res = await deps.fetch(r.url, {
      method: 'POST',
      headers: r.headers,
      body: JSON.stringify(withFiles(r.kind, r.body, files)),
      signal: AbortSignal.timeout(30_000),
    });
    return { status: res.status, content: (await res.text()).slice(0, 1000) };
  } catch {
    return { status: 503, content: '', error: 'No answer from the email service.' };
  }
}

type PlatformMail = { id: number; to: string; subject: string; text: string };

const escapeHtml = (s: string) =>
  s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

/** An email from the platform itself, in the shape of the service whose key is set; null while none is set. */
export function platformRequest(env: Env, m: PlatformMail): Job['request'] {
  const [, name, address] = /^\s*(?:"?([^"<>]*?)"?\s*<)?([^\s<>"@]+@[^\s<>"@]+)>?\s*$/
    .exec(env.PLATFORM_EMAIL_FROM ?? '') ?? [];
  if (!address) return null;
  const from = { name: name || 'sparcleads', address };
  const html = `<div style="white-space:pre-wrap;font-family:sans-serif">${
    escapeHtml(m.text).replace(/https:\/\/[^\s<]+/g, (u) => `<a href="${u}">${u}</a>`)
  }</div>`;
  if (env.PLATFORM_SMTP_HOST && env.PLATFORM_SMTP_USER && env.PLATFORM_SMTP_PASSWORD) {
    return {
      kind: 'smtp',
      host: env.PLATFORM_SMTP_HOST,
      port: Number(env.PLATFORM_SMTP_PORT) || 465,
      user: env.PLATFORM_SMTP_USER,
      password: env.PLATFORM_SMTP_PASSWORD,
      mail: { from, to: m.to, subject: m.subject, text: m.text, html },
    };
  }
  const key = env.PLATFORM_EMAIL_API_KEY;
  if (!key) return null;
  const json = { 'content-type': 'application/json' };
  const full = `${from.name} <${from.address}>`;
  if (key.startsWith('re_')) {
    return {
      kind: 'resend',
      url: 'https://api.resend.com/emails',
      headers: { ...json, authorization: `Bearer ${key}` },
      body: { from: full, to: [m.to], subject: m.subject, text: m.text, html },
    };
  }
  if (key.startsWith('SG.')) {
    return {
      kind: 'sendgrid',
      url: 'https://api.sendgrid.com/v3/mail/send',
      headers: { ...json, authorization: `Bearer ${key}` },
      body: {
        personalizations: [{ to: [{ email: m.to }] }],
        from: { email: from.address, name: from.name },
        subject: m.subject,
        content: [{ type: 'text/plain', value: m.text }, { type: 'text/html', value: html }],
      },
    };
  }
  return {
    kind: 'postmark',
    url: 'https://api.postmarkapp.com/email',
    headers: { ...json, accept: 'application/json', 'x-postmark-server-token': key },
    body: {
      From: full,
      To: m.to,
      Subject: m.subject,
      TextBody: m.text,
      HtmlBody: html,
      MessageStream: 'outbound',
    },
  };
}

/** Sends what waits for the platform's staff. */
export async function platformWork(deps: Deps): Promise<number> {
  const mails = (await rpc(deps, 'platform_mail_claim', { p_limit: 10 })) as PlatformMail[];
  await Promise.all(mails.map(async (m) => {
    const request = platformRequest(deps.env, m);
    const r: Result = request
      ? await send(deps, { id: m.id, files: [], request })
      : { status: 400, content: '', error: 'not_set_up' };
    const ok = r.status >= 200 && r.status < 300;
    await rpc(deps, 'platform_mail_done', {
      p_id: m.id,
      p_error: ok ? null : r.error ?? `${r.status} ${r.content}`.trim(),
      p_retry: r.status === 429 || r.status >= 500,
    }).catch((e) => console.error('email-worker', e instanceof Error ? e.message : 'failed'));
  }));
  return mails.length;
}

const RUN_MS = 60_000;

export async function work(deps: Deps): Promise<number> {
  const start = deps.now();
  let total = 0;
  while (deps.now() - start < RUN_MS) {
    // few at a time: files are held in memory while they are sent
    const jobs = (await rpc(deps, 'email_worker_claim', { p_limit: 4 })) as Job[];
    if (!jobs.length) break;
    await Promise.all(jobs.map(async (j) => {
      const r = await send(deps, j);
      await rpc(deps, 'email_worker_done', {
        p_id: j.id,
        p_status: r.status,
        p_content: r.content,
        p_error: r.error ?? null,
      }).catch((e) => console.error('email-worker', e instanceof Error ? e.message : 'failed'));
    }));
    total += jobs.length;
  }
  return total;
}

export function handle(req: Request, deps: Deps): Response {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || !sameSecret(req.headers.get('x-email-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return new Response('not configured', { status: 500 });
  }
  const say = (e: unknown) => console.error('email-worker', e instanceof Error ? e.message : '');
  deps.defer(Promise.all([work(deps).catch(say), platformWork(deps).catch(say)]));
  return new Response('working', { status: 202 });
}
