// The public lottery-result and merit-list page (spec §3.1 0.9.3, decisions D151):
// /i/<slug>/results/<token>. Serials or admit card numbers only, never names or phones.

export type ResultRow = {
  no: string;
  result: 'selected' | 'waitlist';
  rank?: number | null;
  wait_no?: number | null;
};

export type PublicResults = {
  kind: 'lottery' | 'merit';
  institution: string;
  institution_bn?: string | null;
  slug: string;
  title: string;
  course?: string | null;
  course_bn?: string | null;
  year?: string | null;
  published_at?: string | null;
  confirm_by?: string | null;
  rows: ResultRow[];
};

export const RESULTS_TOKEN = /^[A-Za-z0-9_-]{32,64}$/;

export type ResultsView = {
  heading: string;
  headingBn: string;
  subtitle: string;
  numberLabel: string;
  numberLabelBn: string;
  selected: ResultRow[];
  waitlist: ResultRow[];
  deadline: string | null;
};

const DHAKA = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Dhaka',
  day: 'numeric',
  month: 'short',
  year: 'numeric',
  hour: 'numeric',
  minute: '2-digit',
});

export function formatDhaka(iso: string | null | undefined): string | null {
  if (!iso) return null;
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? null : DHAKA.format(d);
}

export function resultsView(r: PublicResults): ResultsView {
  const lottery = r.kind === 'lottery';
  return {
    heading: lottery ? 'Lottery result' : 'Merit list',
    headingBn: lottery ? 'লটারির ফলাফল' : 'মেধা তালিকা',
    subtitle: [r.title, r.course, r.year].filter(Boolean).join(' · '),
    numberLabel: lottery ? 'Serial' : 'Admit card',
    numberLabelBn: lottery ? 'ক্রমিক' : 'প্রবেশপত্র',
    selected: r.rows.filter((x) => x.result === 'selected'),
    waitlist: r.rows
      .filter((x) => x.result === 'waitlist')
      .sort((a, b) => (a.wait_no ?? 1e9) - (b.wait_no ?? 1e9)),
    deadline: formatDhaka(r.confirm_by),
  };
}

// Calls the public RPC with the anon key; the result is cached for a minute. Returns null when the
// token is not valid, the page belongs to another institution, or Supabase is not reachable.
export async function fetchResults(
  slug: string,
  token: string,
  fetcher: typeof fetch = fetch,
): Promise<PublicResults | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !RESULTS_TOKEN.test(token)) return null;
  try {
    const res = await fetcher(`${url}/rest/v1/rpc/public_results`, {
      method: 'POST',
      headers: { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: JSON.stringify({ p_token: token }),
      next: { revalidate: 60 },
    } as RequestInit);
    if (!res.ok) return null;
    const data = (await res.json()) as PublicResults | null;
    return data && data.slug === slug ? data : null;
  } catch {
    return null;
  }
}
