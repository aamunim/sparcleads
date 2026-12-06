import type { ReactNode } from 'react';
import '../console.css';

// Sign-in and two-step pages: a centred card in the console's look (D222).
export default function AuthLayout({ children }: { children: ReactNode }) {
  return (
    <div className="console auth">
      <div style={{ width: '100%', maxWidth: 420, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <div className="brand" style={{ justifyContent: 'center' }}>
          <span className="brand-mark">S</span>
          <span><b>SparcLeads</b><small>Platform console</small></span>
        </div>
        {children}
      </div>
    </div>
  );
}
