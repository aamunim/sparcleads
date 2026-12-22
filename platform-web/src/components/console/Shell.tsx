'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { Suspense, useEffect, useState, type ReactNode } from 'react';
import { activeNav, initials, NAV } from '@/lib/consoleUi';
import { CommandPalette } from './CommandPalette';
import { Icon } from './Icon';
import { LangSwitch, useT } from './Lang';
import { Toast } from './Toast';

// The console frame (D222): grouped sidebar with counts, a top bar with search, and toasts.
export function Shell({ email, role, badges, signOut, children }: {
  email: string; role: string; badges: { support: number; deletions: number }; signOut: () => Promise<void>; children: ReactNode;
}) {
  const t = useT();
  const path = usePathname();
  const [open, setOpen] = useState(false);
  useEffect(() => { setOpen(false); }, [path]);
  const current = activeNav(path);
  return (
    <div className={`shell${open ? ' open' : ''}`}>
      <div className="scrim" onClick={() => setOpen(false)} />
      <aside className="sidebar" aria-label={t('Console menu')}>
        <Link href="/console/dashboard" className="brand">
          <span className="brand-mark">S</span>
          <span><b>{t('SparcLeads')}</b><small>{t('Platform console')}</small></span>
        </Link>
        <nav aria-label={t('Main')} style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
          {NAV.map((g) => (
            <div className="nav-group" key={g.title}>
              <h3>{t(g.title)}</h3>
              {g.items.map((i) => {
                const n = i.badge ? badges[i.badge] : 0;
                return (
                  <Link key={i.href} href={i.href} className="nav-link" aria-current={current === i.href ? 'page' : undefined}>
                    <Icon name={i.icon} />
                    {t(i.label)}
                    {n > 0 && <span className={`badge${i.badge === 'deletions' ? ' soft' : ''}`} aria-label={t('{0} waiting', n)}>{n}</span>}
                  </Link>
                );
              })}
            </div>
          ))}
        </nav>
        <div className="sidebar-foot">
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, minWidth: 0 }}>
            <span className="avatar">{initials(email.split('@')[0] || '?')}</span>
            <span style={{ minWidth: 0 }}>
              <span style={{ display: 'block', fontWeight: 600, overflow: 'hidden', textOverflow: 'ellipsis' }}>{email}</span>
              <span className="muted">{t(role)}</span>
            </span>
          </div>
          <form action={signOut}>
            <button type="submit" className="ghost small" style={{ width: '100%', justifyContent: 'flex-start' }}>
              <Icon name="logout" size={16} /> {t('Sign out')}
            </button>
          </form>
        </div>
      </aside>
      <div className="content">
        <header className="topbar">
          <button type="button" className="ghost icon menu-btn" aria-label={t('Open menu')} aria-expanded={open} onClick={() => setOpen(true)}>
            <Icon name="menu" />
          </button>
          <CommandPalette />
          <span className="spacer" />
          <LangSwitch />
          <Link href="/console/new" className="btn" aria-label={t('New institution')}><Icon name="plus" size={16} /> <span className="hide-sm">{t('New institution')}</span></Link>
        </header>
        {children}
      </div>
      <Suspense fallback={null}><Toast /></Suspense>
    </div>
  );
}
