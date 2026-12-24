import Link from 'next/link';
import { dhakaTime, TOPIC_KIND, TOPIC_STATUS } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { getT } from '@/lib/consoleLang';
import { setSupportMail } from './actions';

type Row = { chat_user: string; name: string; institution: string | null; last_at: string; last: string | null; unread: number; open_topics: number };
type Mail = { on: boolean; email: string | null; last: { status: string; error: string | null; at: string } | null };
type Topic = { id: string; chat_user: string; name: string; kind: string; message: string; status: string; updated_at: string };

// Support inbox (§8.1, §8.4): every person's chat, newest first, and the open topics.
export default async function SupportInbox({ searchParams }: { searchParams: Promise<{ q?: string }> }) {
  const tr = await getT();
  const { q } = await searchParams;
  const supabase = await serverSupabase();
  const [{ data: rows, error }, { data: topics }, { data: mailData }] = await Promise.all([
    supabase!.rpc('chat_inbox', { p_search: q || null }),
    supabase!.rpc('chat_open_topics'),
    supabase!.rpc('support_mail_get'),
  ]);
  if (error) return <ErrorNote message={error.message} />;
  const chats = (rows ?? []) as Row[];
  const open = (topics ?? []) as Topic[];
  const mail = mailData as unknown as Mail | null;
  return (
    <main>
      <PageHeader title={tr('Support inbox')} subtitle={tr('{0} chat(s) with unread messages · {1} open topic(s)', chats.filter((c) => c.unread > 0).length, open.length)} />
      <form className="row">
        <input name="q" defaultValue={q ?? ''} placeholder={tr('Search by name')} />
        <button type="submit">{tr('Search')}</button>
      </form>
      {mail && (
        <form action={setSupportMail} className="row">
          <input type="hidden" name="on" value={mail.on ? 'false' : 'true'} />
          <span>
            {mail.on ? tr('New messages are also emailed to {0}.', mail.email ?? '—') : tr('You get no email about new messages.')}
            {mail.on && mail.last?.status === 'failed' && (
              <strong> {mail.last.error === 'not_set_up'
                ? tr('The last one was not sent: the platform has no email sender yet (PLATFORM_EMAIL_FROM and its key).')
                : tr('The last one was not sent: {0}', mail.last.error ?? '')}</strong>
            )}
          </span>
          <button type="submit" className="secondary small">{mail.on ? tr('Stop these emails') : tr('Email me')}</button>
        </form>
      )}
      <h2>{tr('Open topics (')}{open.length})</h2>
      <ul>
        {open.map((t) => (
          <li key={t.id}>
            <Link href={`/console/support/${t.chat_user}`}>{tr(TOPIC_KIND[t.kind] ?? t.kind)} · {t.name}</Link> · {tr(TOPIC_STATUS[t.status] ?? t.status)} · {t.message} <span className="muted">{dhakaTime(t.updated_at)}</span>
          </li>
        ))}
        {open.length === 0 && <li>{tr('None')}</li>}
      </ul>
      <h2>{tr('Chats')}</h2>
      <div className="table-wrap"><table>
        <thead><tr><th>{tr('Person')}</th><th>{tr('Institution')}</th><th>{tr('Last message')}</th><th>{tr('Unread')}</th><th>{tr('Open topics')}</th><th>{tr('When')}</th></tr></thead>
        <tbody>
          {chats.map((r) => (
            <tr key={r.chat_user}>
              <td><Link href={`/console/support/${r.chat_user}`}>{r.name}</Link></td>
              <td>{r.institution ?? '—'}</td>
              <td>{r.last ?? ''}</td>
              <td>{r.unread > 0 ? <strong>{r.unread}</strong> : 0}</td>
              <td>{r.open_topics}</td>
              <td className="muted">{dhakaTime(r.last_at)}</td>
            </tr>
          ))}
          {chats.length === 0 && <tr><td colSpan={6}>{tr('No chats yet')}</td></tr>}
        </tbody>
      </table></div>
    </main>
  );
}
