import Link from 'next/link';
import { dhakaTime, TOPIC_KIND, TOPIC_STATUS } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { sendReply, setTopicStatus } from '../actions';
import { getT } from '@/lib/consoleLang';

type Msg = {
  id: string; from_support: boolean; kind: string; body: string; topic_id: string | null; reply_to: string | null;
  files: { path: string; type: string }[]; reactions: Record<string, string[]>; deleted: boolean; created_at: string;
};
type Topic = { id: string; kind: string; message: string; status: string };
type Chat = {
  chat_user: string; name: string; seen_up_to: string | null; messages: Msg[]; topics: Topic[];
  person: { phone: string | null; email: string | null; info: Record<string, string> | null; institutions: { name: string; role: string }[] } | null;
};

// What a message without words is.
const mark = (m: Msg) => (m.files.some((f) => f.type === 'voice') ? '🎙' : '📷');

// One person's chat (§8.1): read it, answer (a reply to a topic joins it), and set each topic's status.
export default async function SupportChat({ params, searchParams }: { params: Promise<{ user: string }>; searchParams: Promise<{ reply?: string }> }) {
  const tr = await getT();
  const { user } = await params;
  const { reply } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('chat_get', { p_chat_user: user, p_limit: 300 });
  if (error) return <ErrorNote message={error.message} />;
  const chat = data as unknown as Chat;
  await supabase!.rpc('chat_mark_read', { p_chat_user: user });
  const paths = chat.messages.flatMap((m) => m.files.map((f) => f.path));
  const urls: Record<string, string> = {};
  if (paths.length > 0) {
    const { data: signed } = await supabase!.storage.from('feedback').createSignedUrls(paths, 600);
    (signed ?? []).forEach((s) => { if (s.path && s.signedUrl) urls[s.path] = s.signedUrl; });
  }
  const byId = new Map(chat.messages.map((m) => [m.id, m]));
  const replying = reply ? byId.get(reply) : undefined;
  const topicOf = (id: string | null) => chat.topics.find((t) => t.id === id);
  return (
    <main>
      <PageHeader
        crumbs={<><Link href="/console/support">{tr('Support inbox')}</Link> / {chat.name}</>}
        title={<>{chat.name}</>}
        subtitle={<>
          {[chat.person?.phone, chat.person?.email].filter(Boolean).join(' · ')}
          {chat.person?.institutions.map((i) => ` · ${i.name} (${i.role})`).join('')}
          {chat.person?.info && <><br />{tr('Device:')} {Object.entries(chat.person.info).map(([k, v]) => `${k} ${v}`).join(' · ')}</>}
        </>}
      />
      <h2>{tr('Topics')}</h2>
      <ul>
        {chat.topics.map((t) => (
          <li key={t.id}>
            {tr(TOPIC_KIND[t.kind] ?? t.kind)} · {t.message} · <strong>{tr(TOPIC_STATUS[t.status] ?? t.status)}</strong>
            <form action={setTopicStatus} className="inline">
              <input type="hidden" name="chat_user" value={user} />
              <input type="hidden" name="topic" value={t.id} />
              {['seen', 'working', 'done', 'wont'].filter((s) => s !== t.status).map((s) => (
                <button key={s} type="submit" name="status" value={s} className="secondary small">{tr(TOPIC_STATUS[s] ?? '')}</button>
              ))}
            </form>
          </li>
        ))}
        {chat.topics.length === 0 && <li>{tr('None')}</li>}
      </ul>
      <h2>{tr('Chat')}</h2>
      <div className="chat card">
        {chat.messages.map((m) => {
          const t = topicOf(m.topic_id);
          if (m.kind === 'status') return <p key={m.id} className="muted center">{m.body} · {dhakaTime(m.created_at)}</p>;
          const quoted = m.reply_to ? byId.get(m.reply_to) : undefined;
          return (
            <div key={m.id} className={m.from_support ? 'msg mine' : 'msg'}>
              {m.kind === 'topic' && t && <p><strong>{tr(TOPIC_KIND[t.kind] ?? '')}</strong> · {tr(TOPIC_STATUS[t.status] ?? '')}</p>}
              {quoted && <p className="muted">↩ {quoted.body.slice(0, 80) || mark(quoted)}</p>}
              {m.deleted ? <p className="muted">{tr('Message deleted')}</p> : <p>{m.body}</p>}
              {m.files.filter((f) => urls[f.path] && f.type === 'voice').map((f) => (
                <audio key={f.path} src={urls[f.path]} controls preload="none" />
              ))}
              {m.files.filter((f) => urls[f.path] && f.type !== 'voice').map((f) => (
                // eslint-disable-next-line @next/next/no-img-element
                <a key={f.path} href={urls[f.path]} target="_blank" rel="noreferrer"><img src={urls[f.path]} alt="" width={160} /></a>
              ))}
              <p className="muted">
                {Object.entries(m.reactions).map(([e, who]) => `${e}${who.length > 1 ? who.length : ''}`).join(' ')} {dhakaTime(m.created_at)}
                {!m.deleted && <> · <Link href={`?reply=${m.id}`}>{tr('Reply')}</Link></>}
              </p>
            </div>
          );
        })}
      </div>
      <form action={sendReply} className="stack">
        <input type="hidden" name="chat_user" value={user} />
        {replying && (
          <p className="muted">
            {tr('Replying to:')} {replying.body.slice(0, 80) || mark(replying)} <Link href={`/console/support/${user}`}>✕</Link>
            <input type="hidden" name="reply_to" value={replying.id} />
          </p>
        )}
        <textarea name="body" required maxLength={4000} rows={3} placeholder={tr('Write a reply')} />
        <button type="submit">{tr('Send')}</button>
      </form>
    </main>
  );
}
