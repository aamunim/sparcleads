'use client';

import { useActionState } from 'react';
import { setSuspended, type SuspendState } from '../../actions';
import { useT } from '@/components/console/Lang';

export function SuspendForm({ id, suspended }: { id: string; suspended: boolean }) {
  const t = useT();
  const [state, action, pending] = useActionState<SuspendState, FormData>(setSuspended, {});
  return (
    <form action={action} className="stack">
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="suspend" value={suspended ? 'false' : 'true'} />
      <label>
        {t('Reason')}
        <input name="reason" required maxLength={300} placeholder={suspended ? t('Why it can open again') : t('Abuse, Owner asked, Security…')} />
      </label>
      {state.error && <p role="alert" className="error">{state.error}</p>}
      {state.status && <p>{t('Status is now')} {t(state.status)}.</p>}
      <button type="submit" disabled={pending}>{suspended ? t('Enable') : t('Suspend')}</button>
    </form>
  );
}
