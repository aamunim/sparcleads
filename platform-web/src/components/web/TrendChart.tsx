'use client';

import { useState, type KeyboardEvent, type PointerEvent } from 'react';
import { useT } from '@/components/console/Lang';
import { niceMax } from '@/lib/webReports';

const W = 600;
const H = 150;

/** Two lines over the same days on one axis; the pointer, or the arrow keys, read one day. */
export function TrendChart({ days, names, title }: { days: { label: string; a: number; b: number }[]; names: [string, string]; title: string }) {
  const t = useT();
  const [at, setAt] = useState<number | null>(null);
  const top = niceMax(Math.max(0, ...days.map((d) => Math.max(d.a, d.b))));
  const n = days.length;
  const x = (i: number) => (n === 1 ? W / 2 : (i * W) / (n - 1));
  const y = (v: number) => H - (v * H) / top;
  const line = (k: 'a' | 'b') => days.map((d, i) => `${x(i).toFixed(1)},${y(d[k]).toFixed(1)}`).join(' ');
  const move = (e: PointerEvent<HTMLDivElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    setAt(Math.min(n - 1, Math.max(0, Math.round(((e.clientX - r.left) / r.width) * (n - 1)))));
  };
  const key = (e: KeyboardEvent) => {
    const step = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!step) return;
    e.preventDefault();
    setAt((i) => Math.min(n - 1, Math.max(0, (i ?? (step > 0 ? -1 : n)) + step)));
  };
  const d = at === null ? null : days[at];
  const left = at === null ? 0 : (x(at) / W) * 100;
  return (
    <figure className="trend">
      <figcaption>
        <b>{title}</b>
        <span className="legend"><i className="s1" />{names[0]}</span>
        <span className="legend"><i className="s2" />{names[1]}</span>
      </figcaption>
      <div className="trend-body">
        <div className="trend-axis" aria-hidden="true"><span>{top}</span><span>{top / 2}</span><span>0</span></div>
        <div className="trend-plot" tabIndex={0} role="group" aria-label={`${title}. ${t('Arrow keys read one day.')}`} onPointerMove={move} onPointerDown={move} onPointerLeave={() => setAt(null)} onBlur={() => setAt(null)} onKeyDown={key}>
          <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" aria-hidden="true">
            {[0, H / 2, H].map((g) => <line key={g} x1={0} x2={W} y1={g} y2={g} className="grid-line" />)}
            <polyline points={line('a')} className="s1" /><polyline points={line('b')} className="s2" />
          </svg>
          {(at !== null || n === 1) && (['a', 'b'] as const).map((k, i) => {
            const j = at ?? 0;
            return <i key={k} className={`dot s${i + 1}`} style={{ left: `${(x(j) / W) * 100}%`, top: `${(y(days[j][k]) / H) * 100}%` }} />;
          })}
          {d && (
            <>
              <i className="cross" style={{ left: `${left}%` }} />
              <div className="tip" role="status" style={left > 60 ? { right: `${100 - left}%`, marginRight: 10 } : { left: `${left}%`, marginLeft: 10 }}>
                <span className="muted">{d.label}</span>
                <span><i className="s1" /><b>{d.a}</b> {names[0]}</span>
                <span><i className="s2" /><b>{d.b}</b> {names[1]}</span>
              </div>
            </>
          )}
        </div>
      </div>
      <div className="trend-days" aria-hidden="true"><span>{days[0]?.label}</span>{n > 1 && <span>{days[n - 1].label}</span>}</div>
    </figure>
  );
}
