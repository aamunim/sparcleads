'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { Suspense, useEffect, useState, type ReactNode } from 'react';
import { Icon } from '@/components/console/Icon';
import { LangSwitch, useT } from '@/components/console/Lang';
import { Toast } from '@/components/console/Toast';
import { initials } from '@/lib/consoleUi';
import { browserSupabase } from '@/lib/supabase/browser';
import { activeWebNav, browserLabel, WEB_NAV, type Theme } from '@/lib/web';
import { ThemeSwitch } from './ThemeSwitch';

const DEVICE_KEY = 'web_device';

/** This browser counts as one of the person's devices (§1.26 §5): it is in their list, and signing it out there ends it here. */
function useDeviceSession() {
  const router = useRouter();
  useEffect(() => {
    const supabase = browserSupabase();
    if (!supabase) return;
    const report = async () => {
      if (document.visibilityState !== 'visible') return;
      let key = localStorage.getItem(DEVICE_KEY);
      if (!key) localStorage.setItem(DEVICE_KEY, key = crypto.randomUUID());
      const { data } = await supabase.rpc('report_app_session', {
        p_device_key: key, p_label: browserLabel(navigator.userAgent), p_platform: 'web', p_app_version: 'web',
      });
      if ((data as { revoked?: boolean } | null)?.revoked) {
        await supabase.auth.signOut({ scope: 'local' });
        router.replace('/app/login');
        router.refresh();
      }
    };
    void report();
    const timer = setInterval(report, 5 * 60_000);
    document.addEventListener('visibilitychange', report);
    return () => { clearInterval(timer); document.removeEventListener('visibilitychange', report); };
  }, [router]);
}

// The frame of the institutions' website (D338), in the console's look.
export function WebShell({ theme, institution, person, email, more, allowed, signOut, children }: {
  theme: Theme; institution: string; person: string; email: string; more: boolean; allowed: { students: boolean; discounts: boolean; reports: boolean }; signOut: () => Promise<void>; children: ReactNode;
}) {
  const t = useT();
  const path = usePathname();
  const [open, setOpen] = useState(false);
  useEffect(() => { setOpen(false); }, [path]);
  useDeviceSession();
  const current = activeWebNav(path);
  return (
    <div className={`shell${open ? ' open' : ''}`}>
      <div className="scrim" onClick={() => setOpen(false)} />
      <aside className="sidebar" aria-label={t('Menu')}>
        <Link href="/app" className="brand">
          <span className="brand-mark">{initials(institution).slice(0, 1)}</span>
          <span style={{ minWidth: 0 }}><b>{institution}</b><small>{t('Admission Tracker')}</small></span>
        </Link>
        <nav aria-label={t('Main')} style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
          {WEB_NAV.map((g) => (
            <div className="nav-group" key={g.title}>
              <h3>{t(g.title)}</h3>
              {g.items.filter((i) => !i.only || allowed[i.only]).map((i) => (
                <Link key={i.href} href={i.href} className="nav-link" aria-current={current === i.href ? 'page' : undefined}>
                  <Icon name={i.icon} />{t(i.label)}
                </Link>
              ))}
            </div>
          ))}
        </nav>
        <div className="sidebar-foot">
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, minWidth: 0 }}>
            <span className="avatar">{initials(person || email.split('@')[0] || '?')}</span>
            <span style={{ minWidth: 0 }}>
              <span style={{ display: 'block', fontWeight: 600, overflow: 'hidden', textOverflow: 'ellipsis' }}>{person || email}</span>
              {person && <span className="muted" style={{ display: 'block', overflow: 'hidden', textOverflow: 'ellipsis' }}>{email}</span>}
            </span>
          </div>
          {more && <Link href="/app/choose" className="nav-link"><Icon name="building" size={16} /> {t('Another institution')}</Link>}
          <Link href="/app/password" className="nav-link"><Icon name="shield" size={16} /> {t('Change password')}</Link>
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
          <span className="spacer" />
          <ThemeSwitch theme={theme} />
          <LangSwitch />
        </header>
        {children}
      </div>
      <Suspense fallback={null}><Toast /></Suspense>
    </div>
  );
}
