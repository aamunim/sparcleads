'use client';

import type { ReactNode } from 'react';
import { statusLabel } from '@/lib/console';
import { healthTone, meterLevel, sparkPoints, statusTone, type IconName, type Tone } from '@/lib/consoleUi';
import { Icon } from './Icon';
import { useT } from './Lang';

// Building blocks of the console (D222). They know the language, so they run in the browser too (D327).

export function PageHeader({ title, subtitle, actions, crumbs }: { title: ReactNode; subtitle?: ReactNode; actions?: ReactNode; crumbs?: ReactNode }) {
  return (
    <div className="page-head">
      <div>
        {crumbs && <div className="crumbs">{crumbs}</div>}
        <h1>{title}</h1>
        {subtitle && <p>{subtitle}</p>}
      </div>
      {actions && <div className="actions">{actions}</div>}
    </div>
  );
}

export function Card({ title, actions, children, className, flush, id }: {
  title?: ReactNode; actions?: ReactNode; children?: ReactNode; className?: string; flush?: boolean; id?: string;
}) {
  return (
    <section id={id} className={['card', flush ? 'flush' : '', className ?? ''].join(' ').trim()}>
      {(title || actions) && (
        <div className="card-head">
          {typeof title === 'string' ? <h2>{title}</h2> : title}
          {actions && <div className="actions">{actions}</div>}
        </div>
      )}
      {children}
    </section>
  );
}

export function Pill({ tone = 'neutral', children }: { tone?: Tone; children: ReactNode }) {
  return <span className={`pill tone-${tone}`}>{children}</span>;
}

export function StatusPill({ status }: { status: string }) {
  const t = useT();
  return <Pill tone={statusTone(status)}>{t(statusLabel(status))}</Pill>;
}

export function Sparkline({ values, label, tone = 'info', width = 120, height = 28 }: { values: number[]; label: string; tone?: Tone; width?: number; height?: number }) {
  if (values.length < 2) return null;
  const color = tone === 'ok' ? 'var(--c-ok)' : tone === 'danger' ? 'var(--c-danger)' : tone === 'warn' ? 'var(--c-warn)' : 'var(--c-primary)';
  return (
    <svg viewBox={`0 0 ${width} ${height}`} width="100%" height={height} preserveAspectRatio="none" role="img" aria-label={label}>
      <polyline points={sparkPoints(values, width, height)} fill="none" stroke={color} strokeWidth={2} strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
    </svg>
  );
}

export function Kpi({ label, value, sub, subTone, spark, sparkTone, href }: {
  label: string; value: ReactNode; sub?: ReactNode; subTone?: 'up' | 'down' | 'flat'; spark?: number[]; sparkTone?: Tone; href?: string;
}) {
  const t = useT();
  const body = (
    <>
      <span className="label">{label}</span>
      <span className="value">{value}</span>
      {sub && <span className={`sub ${subTone === 'up' ? 'up' : subTone === 'down' ? 'down' : 'muted'}`}>{sub}</span>}
      {spark && <Sparkline values={spark} label={t('{0} trend', label)} tone={sparkTone} />}
    </>
  );
  return href ? <a className="card kpi" href={href}>{body}</a> : <div className="card kpi">{body}</div>;
}

export function Meter({ used, max }: { used: number; max: number | null | undefined }) {
  const { pct, tone } = meterLevel(used, max);
  return <div className={`meter ${tone}`} role="presentation"><span style={{ width: `${max ? pct : 0}%` }} /></div>;
}

export function Health({ value }: { value: number }) {
  const t = useT();
  const tone = healthTone(value);
  return (
    <span className="health" title={t('Health {0} of 100', value)}>
      <span className={`meter ${tone}`}><span style={{ width: `${Math.max(4, Math.min(100, value))}%` }} /></span>
      {value}
    </span>
  );
}

export function IconTile({ icon, tone }: { icon: IconName; tone: Tone }) {
  return <span className={`icon-tile tone-${tone}`}><Icon name={icon} /></span>;
}

export function Empty({ title, hint, action }: { title: string; hint?: ReactNode; action?: ReactNode }) {
  return (
    <div className="empty">
      <b>{title}</b>
      {hint && <span>{hint}</span>}
      {action}
    </div>
  );
}

export function Tabs({ items, active, label }: { items: { key: string; label: string; href: string; count?: number | null; danger?: boolean }[]; active: string | null; label: string }) {
  return (
    <nav className="tabs" aria-label={label}>
      {items.map((t) => (
        <a key={t.key} href={t.href} aria-current={t.key === active ? 'page' : undefined} className={t.danger ? 'danger-tab' : undefined}>
          {t.label}
          {t.count != null && <span className="count">{t.count}</span>}
        </a>
      ))}
    </nav>
  );
}

export function ErrorNote({ message, retry }: { message: string; retry?: string }) {
  const t = useT();
  return (
    <main>
      <Card>
        <p role="alert" className="error">{t(message)}</p>
        {retry && <p><a href={retry} className="btn secondary">{t('Try again')}</a></p>}
      </Card>
    </main>
  );
}
