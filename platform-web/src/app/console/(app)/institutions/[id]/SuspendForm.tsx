'use client';

import { useActionState } from 'react';
import { setSuspended, type SuspendState } from '../../actions';

export function SuspendForm({ id, suspended }: { id: string; suspended: boolean }) {
  const [state, action, pending] = useActionState<SuspendState, FormData>(setSuspended, {});
  return (
    <form action={action} className="stack">
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="suspend" value={suspended ? 'false' : 'true'} />
      <label>
        Reason
        <input name="reason" required maxLength={300} placeholder={suspended ? 'Why it can open again' : 'Abuse, Owner asked, Security…'} />
      </label>
      {state.error && <p role="alert" className="error">{state.error}</p>}
      {state.status && <p>Status is now {state.status}.</p>}
      <button type="submit" disabled={pending}>{suspended ? 'Enable' : 'Suspend'}</button>
    </form>
  );
}
