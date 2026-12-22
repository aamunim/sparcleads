import Link from 'next/link';
import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { solveCrash } from '../support/actions';
import { getT } from '@/lib/consoleLang';

type Crash = {
  id: string; name: string; message: string | null; stack: string | null; screen: string | null; versions: string[];
  count: number; people: number; first_seen: string; last_seen: string; status: string; solved_version: string | null;
};

// Crash reports (§8.1): repeats counted on one row; a solved crash opens again on a new version.
export default async function Crashes({ searchParams }: { searchParams: Promise<{ all?: string }> }) {
  const t = await getT();
  const { all } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('crash_inbox', { p_show_solved: all === '1' });
  if (error) return <ErrorNote message={error.message} />;
  const crashes = (data ?? []) as unknown as Crash[];
  return (
    <main>
      <PageHeader title={t('Crash reports')} />
      <p>{all === '1' ? <Link href="/console/crashes">{t('Show open only')}</Link> : <Link href="/console/crashes?all=1">{t('Show solved too')}</Link>}</p>
      {crashes.length === 0 && <p>{t('No crashes 🎉')}</p>}
      {crashes.map((c) => (
        <details key={c.id}>
          <summary>
            {c.status === 'solved' ? '✅' : '🔴'} <strong>{c.name}</strong> {c.message ?? ''} · {c.count}× · {c.people} {t('people ·')} {c.screen ?? '—'} {t('· versions')} {c.versions.join(', ')} {t('· last')} {dhakaTime(c.last_seen)}
          </summary>
          <pre>{c.stack}</pre>
          <p className="muted">{t('First seen')} {dhakaTime(c.first_seen)}{c.solved_version ? t(' · solved in {0}', c.solved_version) : ''}</p>
          <form action={solveCrash}>
            <input type="hidden" name="id" value={c.id} />
            <input type="hidden" name="solved" value={c.status === 'solved' ? 'false' : 'true'} />
            <button type="submit">{c.status === 'solved' ? t('Open again') : t('Mark solved')}</button>
          </form>
        </details>
      ))}
    </main>
  );
}
