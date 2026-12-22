import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { endAnnouncement, saveAnnouncement } from './actions';
import { getT } from '@/lib/consoleLang';
import type { T } from '@/lib/consoleText';

type Audience = { plans?: string[]; statuses?: string[]; institutions?: string[]; roles?: string[]; below_version?: string };
type Ann = {
  id: string; title_en: string; title_bn: string; body_en: string; body_bn: string; severity: string; button_label: string | null;
  button_url: string | null; audience: Audience; push: boolean; starts_at: string; ends_at: string | null; state: string;
  seen: number; dismissed: number; by: string | null;
};

const STATUSES = ['trial', 'active', 'past_due', 'grace', 'read_only', 'suspended'];
const ROLES = ['owner', 'admin', 'manager', 'counsellor', 'accounts', 'viewer'];

function audienceText(a: Audience, t: T): string {
  const parts = [
    a.plans?.length ? t('plans {0}', a.plans.join(', ')) : '',
    a.statuses?.length ? t('status {0}', a.statuses.map((x) => t(x)).join(', ')) : '',
    a.institutions?.length ? t('{0} institution(s)', a.institutions.length) : '',
    a.roles?.length ? t('roles {0}', a.roles.map((x) => t(x)).join(', ')) : '',
    a.below_version ? t('app below {0}', a.below_version) : '',
  ].filter(Boolean);
  return parts.length ? parts.join(' · ') : t('Everyone');
}

// Announcements (§8.4.7): in-app banner (and push once at the start), targeted by plan, status, institution, role and app version.
export default async function Announcements({ searchParams }: { searchParams: Promise<{ edit?: string }> }) {
  const t = await getT();
  const { edit } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_announcements');
  if (error) return <ErrorNote message={error.message} />;
  const list = (data ?? []) as unknown as Ann[];
  const { data: pl } = await supabase!.rpc('platform_plans');
  const plans = (pl ?? []) as unknown as { key: string; name_en: string }[];
  const e = list.find((a) => a.id === edit);
  const sizeOf = async (a: Audience) => {
    const { data: s } = await supabase!.rpc('platform_announcement_audience', { p_audience: a as never });
    return s as unknown as { institutions: number; people: number } | null;
  };
  const sizes = await Promise.all(list.map((a) => sizeOf(a.audience)));
  const local = (iso: string | null | undefined) => (iso ? new Date(new Date(iso).getTime() + 6 * 3600e3).toISOString().slice(0, 16) : '');
  return (
    <main>
      <PageHeader title={t('Announcements')} />
      <div className="table-wrap"><table>
        <thead><tr><th>{t('Title')}</th><th>{t('State')}</th><th>{t('Audience')}</th><th>{t('Starts / ends')}</th><th>{t('Seen / dismissed')}</th><th></th></tr></thead>
        <tbody>
          {list.map((a, i) => (
            <tr key={a.id}>
              <td><strong>{a.title_en}</strong><div className="muted">{a.title_bn} · {t(a.severity)}{a.push ? t(' · push') : ''}</div></td>
              <td>{t(a.state)}</td>
              <td className="muted">{audienceText(a.audience, t)}<div>{sizes[i] ? t('{0} institutions · about {1} people', sizes[i]!.institutions, sizes[i]!.people) : ''}</div></td>
              <td className="muted">{dhakaTime(a.starts_at)}<div>{a.ends_at ? dhakaTime(a.ends_at) : t('no end')}</div></td>
              <td>{a.seen} / {a.dismissed}</td>
              <td>
                <a href={`/console/announcements?edit=${a.id}`}>{t('Edit')}</a>
                {a.state !== 'ended' && (
                  <form action={endAnnouncement}><input type="hidden" name="id" value={a.id} /><button type="submit">{t('End now')}</button></form>
                )}
              </td>
            </tr>
          ))}
          {list.length === 0 && <tr><td colSpan={6}>{t('Nothing here yet')}</td></tr>}
        </tbody>
      </table></div>
      <h2>{e ? t('Edit announcement') : t('New announcement')}</h2>
      <form action={saveAnnouncement} className="stack" key={e?.id ?? 'new'}>
        {e && <input type="hidden" name="id" value={e.id} />}
        <label>{t('Title (English)')}<input name="title_en" required maxLength={80} defaultValue={e?.title_en} /></label>
        <label>{t('Title (Bangla)')}<input name="title_bn" required maxLength={80} defaultValue={e?.title_bn} /></label>
        <label>{t('Body (English)')}<textarea name="body_en" maxLength={500} rows={3} defaultValue={e?.body_en} /></label>
        <label>{t('Body (Bangla)')}<textarea name="body_bn" maxLength={500} rows={3} defaultValue={e?.body_bn} /></label>
        <label>{t('Severity')}
          <select name="severity" defaultValue={e?.severity ?? 'info'}>
            <option value="info">{t('Info')}</option>
            <option value="warning">{t('Warning')}</option>
            <option value="critical">{t('Critical (can\'t be dismissed)')}</option>
          </select>
        </label>
        <label>{t('Button label')}<input name="button_label" maxLength={20} defaultValue={e?.button_label ?? ''} /></label>
        <label>{t('Button goes to (https://… or an app route like /plan)')}<input name="button_url" maxLength={300} defaultValue={e?.button_url ?? ''} /></label>
        <label className="check"><input type="checkbox" name="push" defaultChecked={e?.push} /> {t('Also send a push once at the start')}</label>
        <fieldset>
          <legend>{t('Who sees it (nothing ticked = everyone)')}</legend>
          <div className="row">{plans.map((p) => (
            <label key={p.key}><input type="checkbox" name="plans" value={p.key} defaultChecked={e?.audience.plans?.includes(p.key)} /> {p.name_en}</label>
          ))}</div>
          <div className="row">{STATUSES.map((s) => (
            <label key={s}><input type="checkbox" name="statuses" value={s} defaultChecked={e?.audience.statuses?.includes(s)} /> {t(s)}</label>
          ))}</div>
          <div className="row">{ROLES.map((r) => (
            <label key={r}><input type="checkbox" name="roles" value={r} defaultChecked={e?.audience.roles?.includes(r)} /> {t(r)}</label>
          ))}</div>
          <label>{t('Institution ids (one per line)')}<textarea name="institutions" rows={2} defaultValue={(e?.audience.institutions ?? []).join('\n')} /></label>
          <label>{t('Only app versions below')}<input name="below_version" placeholder="1.6.0" defaultValue={e?.audience.below_version ?? ''} /></label>
        </fieldset>
        <label>{t('Starts (Dhaka; empty = now)')}<input type="datetime-local" name="starts_at" defaultValue={local(e?.starts_at)} /></label>
        <label>{t('Ends (Dhaka; empty = never)')}<input type="datetime-local" name="ends_at" defaultValue={local(e?.ends_at)} /></label>
        <button type="submit">{t('Save')}</button>
      </form>
    </main>
  );
}
