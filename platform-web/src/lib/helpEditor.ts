// The console's help editor (D292): articles, tips and tours from `platform_help_list`, saved through
// `platform_help_save`. These turn the editor's form fields into the rows the server takes.

export const HELP_CATEGORIES = [
  'getting_started', 'leads', 'calls', 'follow_ups', 'admission', 'fees', 'reports', 'settings', 'troubleshooting',
] as const;
export const TOUR_ROLES = ['caller', 'team_lead', 'admin', 'accounts'] as const;
export const HELP_STATUSES = ['draft', 'published', 'archived'] as const;
/** A tour has 3 to 8 steps. */
export const TOUR_STEPS = 8;

export type HelpArticle = {
  key: string; title_en: string; title_bn: string; body_en: string; body_bn: string; category: string;
  tags: string[]; roles: string[]; module_key: string | null; min_version_code: number; video_url: string | null;
  status: string; version: number; updated_at: string; up: number; down: number;
};
export type HelpTip = {
  tip_key: string; title_en: string; title_bn: string; body_en: string; body_bn: string; article_key: string | null;
  status: string; updated_at: string;
};
export type TourStep = { anchor: string; title_en: string; title_bn: string; body_en: string; body_bn: string; module?: string };
export type HelpTour = { key: string; roles: string[]; screen: string | null; steps: TourStep[]; version: number; status: string; updated_at: string };
export type HelpList = {
  articles: HelpArticle[]; tips: HelpTip[]; tours: HelpTour[]; modules: { key: string; name_en: string }[];
};

type Get = (k: string) => string[];
const one = (get: Get, k: string) => (get(k)[0] ?? '').trim();
const words = (s: string) => s.split(/[,\n]/).map((x) => x.trim()).filter(Boolean);

export function articleFromForm(get: Get): Record<string, unknown> {
  const n = Number.parseInt(one(get, 'min_version_code'), 10);
  return {
    key: one(get, 'key').toLowerCase(),
    title_en: one(get, 'title_en'),
    title_bn: one(get, 'title_bn'),
    body_en: get('body_en')[0] ?? '',
    body_bn: get('body_bn')[0] ?? '',
    category: one(get, 'category'),
    tags: words(one(get, 'tags')),
    roles: words(one(get, 'roles')),
    module_key: one(get, 'module_key') || null,
    min_version_code: Number.isFinite(n) && n > 0 ? n : 1,
    video_url: one(get, 'video_url') || null,
    status: one(get, 'status') || 'draft',
  };
}

export function tipFromForm(get: Get): Record<string, unknown> {
  return {
    tip_key: one(get, 'tip_key'),
    title_en: one(get, 'title_en'),
    title_bn: one(get, 'title_bn'),
    body_en: one(get, 'body_en'),
    body_bn: one(get, 'body_bn'),
    article_key: one(get, 'article_key') || null,
    status: one(get, 'status') || 'published',
  };
}

/** Steps come as `step<i>_<field>`; a step with nothing typed is left out. */
export function tourFromForm(get: Get): Record<string, unknown> {
  const steps: TourStep[] = [];
  for (let i = 0; i < TOUR_STEPS; i++) {
    const f = (k: string) => one(get, `step${i}_${k}`);
    const s: TourStep = { anchor: f('anchor'), title_en: f('title_en'), title_bn: f('title_bn'), body_en: f('body_en'), body_bn: f('body_bn') };
    if (f('module')) s.module = f('module');
    if (Object.values(s).every((v) => !v)) continue;
    steps.push(s);
  }
  return {
    key: one(get, 'key'),
    roles: get('roles').map((r) => r.trim()).filter((r) => (TOUR_ROLES as readonly string[]).includes(r)),
    screen: one(get, 'screen') || null,
    steps,
    status: one(get, 'status') || 'published',
  };
}

/** A problem the server would refuse, said before sending; null when the tour looks right. */
export function tourProblem(row: Record<string, unknown>): string | null {
  const steps = row.steps as TourStep[];
  if (steps.length < 3 || steps.length > TOUR_STEPS) return 'A tour has 3 to 8 steps.';
  const bad = steps.findIndex((s) => !s.anchor || !between(s.title_en, 40) || !between(s.title_bn, 40)
    || !between(s.body_en, 160) || !between(s.body_bn, 160));
  return bad >= 0 ? `Step ${bad + 1} needs an anchor, a title (≤40) and a text (≤160) in both languages.` : null;
}

const between = (s: string, max: number) => s.length >= 1 && s.length <= max;

/** "👍 3 · 👎 1 (75 %)" for an article's feedback; "No votes yet" without any. */
export function votesText(up: number, down: number): string {
  const all = up + down;
  return all === 0 ? 'No votes yet' : `👍 ${up} · 👎 ${down} (${Math.round((up / all) * 100)} %)`;
}
