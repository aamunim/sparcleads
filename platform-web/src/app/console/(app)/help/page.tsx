import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { Card, ErrorNote, PageHeader, Pill, Tabs } from '@/components/console/ui';
import {
  HELP_CATEGORIES, HELP_STATUSES, TOUR_ROLES, TOUR_STEPS, votesText,
  type HelpArticle, type HelpList, type HelpTip, type HelpTour,
} from '@/lib/helpEditor';
import { saveHelp } from './actions';
import { getT } from '@/lib/consoleLang';

type Feedback = { up: number; down: number; comments: { comment: string; at: string }[] };
const tone = (s: string) => (s === 'published' ? 'ok' : s === 'draft' ? 'warn' : 'neutral');

async function StatusSelect({ value, fallback }: { value?: string; fallback: string }) {
  const tr = await getT();
  return (
    <label>{tr('Status')}
      <select name="status" defaultValue={value ?? fallback}>
        {HELP_STATUSES.map((s) => <option key={s} value={s}>{s}</option>)}
      </select>
    </label>
  );
}

// Help content (§1.32.6, D53, D292): the articles, tips and tours every app reads, with each article's 👍 / 👎.
export default async function HelpContent({ searchParams }: { searchParams: Promise<{ tab?: string; edit?: string; new?: string }> }) {
  const tr = await getT();
  const { tab = 'articles', edit, new: fresh } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_help_list');
  if (error) return <ErrorNote message={error.message} />;
  const list = data as unknown as HelpList;
  const tabs = [
    { key: 'articles', label: tr('Articles'), href: '/console/help?tab=articles', count: list.articles.length },
    { key: 'tips', label: tr('Tips'), href: '/console/help?tab=tips', count: list.tips.length },
    { key: 'tours', label: tr('Tours'), href: '/console/help?tab=tours', count: list.tours.length },
  ];
  const editing = edit !== undefined || fresh !== undefined;
  const newLink = <a className="btn" href={`/console/help?tab=${tab}&new=1`}>{tr('New')}</a>;
  return (
    <main>
      <PageHeader
        title={tr('Help content')}
        subtitle={tr('Articles need English and Bangla before they publish; saving a tour shows it to everyone again.')}
        actions={newLink}
      />
      <Tabs items={tabs} active={tab} label={tr('Help content')} />
      {tab === 'articles' && <Articles list={list} edit={editing ? list.articles.find((a) => a.key === edit) ?? null : undefined} />}
      {tab === 'tips' && <Tips list={list} edit={editing ? list.tips.find((t) => t.tip_key === edit) ?? null : undefined} />}
      {tab === 'tours' && <Tours list={list} edit={editing ? list.tours.find((t) => t.key === edit) ?? null : undefined} />}
    </main>
  );
}

/** [edit]: undefined shows no form, null a new one, a row its edit form. */
async function Articles({ list, edit }: { list: HelpList; edit: HelpArticle | null | undefined }) {
  const tr = await getT();
  let fb: Feedback | null = null;
  if (edit) {
    const supabase = await serverSupabase();
    const { data } = await supabase!.rpc('platform_help_feedback', { p_article_key: edit.key });
    fb = data as unknown as Feedback;
  }
  return (
    <>
      <div className="table-wrap"><table>
        <thead><tr><th>{tr('Article')}</th><th>{tr('Category')}</th><th>{tr('Status')}</th><th>{tr('Feedback')}</th><th>{tr('Updated')}</th><th></th></tr></thead>
        <tbody>
          {list.articles.map((a) => (
            <tr key={a.key}>
              <td><strong>{a.title_en}</strong><div className="muted">{a.title_bn} · {a.key} · v{a.version}</div></td>
              <td>{a.category}</td>
              <td><Pill tone={tone(a.status)}>{tr(a.status)}</Pill></td>
              <td className="muted">{votesText(a.up, a.down)}</td>
              <td className="muted">{dhakaTime(a.updated_at)}</td>
              <td><a href={`/console/help?tab=articles&edit=${encodeURIComponent(a.key)}`}>{tr('Edit')}</a></td>
            </tr>
          ))}
          {list.articles.length === 0 && <tr><td colSpan={6}>{tr('Nothing here yet')}</td></tr>}
        </tbody>
      </table></div>
      {edit !== undefined && (
        <Card title={edit ? tr('Edit “{0}”', edit.title_en) : tr('New article')}>
          {fb && (
            <div className="stack">
              <p><strong>{votesText(fb.up, fb.down)}</strong></p>
              {fb.comments.length > 0 && (
                <ul>{fb.comments.map((c, i) => <li key={i}>{c.comment} <span className="muted">· {dhakaTime(c.at)}</span></li>)}</ul>
              )}
            </div>
          )}
          <form action={saveHelp} className="stack" key={edit?.key ?? 'new'}>
            <input type="hidden" name="kind" value="article" />
            <label>{tr('Key (a-z, 0-9, -)')}
              <input name="key" required pattern="[a-z0-9-]{2,60}" defaultValue={edit?.key} readOnly={!!edit} />
            </label>
            <label>{tr('Title (English)')}<input name="title_en" required maxLength={120} defaultValue={edit?.title_en} /></label>
            <label>{tr('Title (Bangla)')}<input name="title_bn" required maxLength={120} defaultValue={edit?.title_bn} /></label>
            <label>{tr('Text (English)')}<textarea name="body_en" maxLength={20000} rows={10} defaultValue={edit?.body_en} /></label>
            <label>{tr('Text (Bangla)')}<textarea name="body_bn" maxLength={20000} rows={10} defaultValue={edit?.body_bn} /></label>
            <label>{tr('Category')}
              <select name="category" defaultValue={edit?.category ?? 'getting_started'}>
                {HELP_CATEGORIES.map((c) => <option key={c} value={c}>{c}</option>)}
              </select>
            </label>
            <label>{tr('Search words (comma between)')}<input name="tags" defaultValue={edit?.tags.join(', ')} /></label>
            <label>{tr('Only for roles (comma between; empty = everyone)')}<input name="roles" defaultValue={edit?.roles.join(', ')} /></label>
            <label>{tr('Only when this module is on')}
              <select name="module_key" defaultValue={edit?.module_key ?? ''}>
                <option value="">{tr('Any')}</option>
                {list.modules.map((m) => <option key={m.key} value={m.key}>{m.name_en}</option>)}
              </select>
            </label>
            <label>{tr('From app version code')}<input name="min_version_code" type="number" min={1} defaultValue={edit?.min_version_code ?? 1} /></label>
            <label>{tr('Video (https://…)')}<input name="video_url" type="url" defaultValue={edit?.video_url ?? ''} /></label>
            <StatusSelect value={edit?.status} fallback="draft" />
            <button type="submit">{tr('Save')}</button>
          </form>
        </Card>
      )}
    </>
  );
}

async function Tips({ list, edit }: { list: HelpList; edit: HelpTip | null | undefined }) {
  const tr = await getT();
  return (
    <>
      <div className="table-wrap"><table>
        <thead><tr><th>{tr('Tip')}</th><th>{tr('Article')}</th><th>{tr('Status')}</th><th>{tr('Updated')}</th><th></th></tr></thead>
        <tbody>
          {list.tips.map((t) => (
            <tr key={t.tip_key}>
              <td><strong>{t.title_en}</strong><div className="muted">{t.title_bn} · {t.tip_key}</div></td>
              <td className="muted">{t.article_key ?? '—'}</td>
              <td><Pill tone={tone(t.status)}>{tr(t.status)}</Pill></td>
              <td className="muted">{dhakaTime(t.updated_at)}</td>
              <td><a href={`/console/help?tab=tips&edit=${encodeURIComponent(t.tip_key)}`}>{tr('Edit')}</a></td>
            </tr>
          ))}
          {list.tips.length === 0 && <tr><td colSpan={5}>{tr('Nothing here yet')}</td></tr>}
        </tbody>
      </table></div>
      {edit !== undefined && (
        <Card title={edit ? tr('Edit “{0}”', edit.title_en) : tr('New tip')}>
          <form action={saveHelp} className="stack" key={edit?.tip_key ?? 'new'}>
            <input type="hidden" name="kind" value="tip" />
            <label>{tr('Key (a-z, 0-9, _ . -)')}
              <input name="tip_key" required pattern="[a-z0-9_.\-]{2,80}" defaultValue={edit?.tip_key} readOnly={!!edit} />
            </label>
            <label>{tr('Title (English)')}<input name="title_en" required maxLength={60} defaultValue={edit?.title_en} /></label>
            <label>{tr('Title (Bangla)')}<input name="title_bn" required maxLength={60} defaultValue={edit?.title_bn} /></label>
            <label>{tr('Text (English)')}<textarea name="body_en" required maxLength={600} rows={3} defaultValue={edit?.body_en} /></label>
            <label>{tr('Text (Bangla)')}<textarea name="body_bn" required maxLength={600} rows={3} defaultValue={edit?.body_bn} /></label>
            <label>{tr('Read more')}
              <select name="article_key" defaultValue={edit?.article_key ?? ''}>
                <option value="">{tr('No article')}</option>
                {list.articles.map((a) => <option key={a.key} value={a.key}>{a.title_en}</option>)}
              </select>
            </label>
            <StatusSelect value={edit?.status} fallback="published" />
            <button type="submit">{tr('Save')}</button>
          </form>
        </Card>
      )}
    </>
  );
}

async function Tours({ list, edit }: { list: HelpList; edit: HelpTour | null | undefined }) {
  const tr = await getT();
  const steps = Array.from({ length: TOUR_STEPS }, (_, i) => edit?.steps[i]);
  return (
    <>
      <div className="table-wrap"><table>
        <thead><tr><th>{tr('Tour')}</th><th>{tr('Roles')}</th><th>{tr('Steps')}</th><th>{tr('Status')}</th><th>{tr('Updated')}</th><th></th></tr></thead>
        <tbody>
          {list.tours.map((t) => (
            <tr key={t.key}>
              <td><strong>{t.key}</strong><div className="muted">{t.screen ?? tr('any screen')} · v{t.version}</div></td>
              <td className="muted">{t.roles.length ? t.roles.join(', ') : tr('everyone')}</td>
              <td>{t.steps.length}</td>
              <td><Pill tone={tone(t.status)}>{tr(t.status)}</Pill></td>
              <td className="muted">{dhakaTime(t.updated_at)}</td>
              <td><a href={`/console/help?tab=tours&edit=${encodeURIComponent(t.key)}`}>{tr('Edit')}</a></td>
            </tr>
          ))}
          {list.tours.length === 0 && <tr><td colSpan={6}>{tr('Nothing here yet')}</td></tr>}
        </tbody>
      </table></div>
      {edit !== undefined && (
        <Card title={edit ? tr('Edit tour “{0}”', edit.key) : tr('New tour')}>
          <form action={saveHelp} className="stack" key={edit?.key ?? 'new'}>
            <input type="hidden" name="kind" value="tour" />
            <label>{tr('Key (a-z, 0-9, _ . -)')}
              <input name="key" required pattern="[a-z0-9_.\-]{2,60}" defaultValue={edit?.key} readOnly={!!edit} />
            </label>
            <fieldset>
              <legend>{tr('For roles (none ticked = everyone)')}</legend>
              <div className="row">{TOUR_ROLES.map((r) => (
                <label key={r}><input type="checkbox" name="roles" value={r} defaultChecked={edit?.roles.includes(r)} /> {r}</label>
              ))}</div>
            </fieldset>
            <label>{tr('Screen')}<input name="screen" maxLength={60} defaultValue={edit?.screen ?? ''} /></label>
            <p className="muted">{tr('3 to 8 steps. Leave a step empty to drop it. Title up to 40 letters, text up to 160, in both languages.')}</p>
            {steps.map((s, i) => (
              <fieldset key={i}>
                <legend>{tr('Step')} {i + 1}</legend>
                <div className="row">
                  <label>{tr('Anchor')}<input name={`step${i}_anchor`} maxLength={60} defaultValue={s?.anchor} /></label>
                  <label>{tr('Only with module')}
                    <select name={`step${i}_module`} defaultValue={s?.module ?? ''}>
                      <option value="">{tr('Any')}</option>
                      {list.modules.map((m) => <option key={m.key} value={m.key}>{m.name_en}</option>)}
                    </select>
                  </label>
                </div>
                <label>{tr('Title (English)')}<input name={`step${i}_title_en`} maxLength={40} defaultValue={s?.title_en} /></label>
                <label>{tr('Title (Bangla)')}<input name={`step${i}_title_bn`} maxLength={40} defaultValue={s?.title_bn} /></label>
                <label>{tr('Text (English)')}<textarea name={`step${i}_body_en`} maxLength={160} rows={2} defaultValue={s?.body_en} /></label>
                <label>{tr('Text (Bangla)')}<textarea name={`step${i}_body_bn`} maxLength={160} rows={2} defaultValue={s?.body_bn} /></label>
              </fieldset>
            ))}
            <StatusSelect value={edit?.status} fallback="published" />
            <button type="submit">{tr('Save')}</button>
          </form>
        </Card>
      )}
    </>
  );
}
