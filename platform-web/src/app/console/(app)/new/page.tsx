'use client';

import { useActionState, useState } from 'react';
import { slugFromName } from '@/lib/console';
import { createInstitution, type CreateState } from '../actions';

export default function NewInstitution() {
  const [state, action, pending] = useActionState<CreateState, FormData>(createInstitution, {});
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [slugEdited, setSlugEdited] = useState(false);

  if (state.inviteLink) {
    return (
      <main>
        <h1>Institution created</h1>
        <p>Send this invite to the owner. It works for 7 days, for the email you entered.</p>
        <p><code>{state.inviteLink}</code></p>
        <p>Code: <strong>{state.code}</strong></p>
        <button type="button" onClick={() => navigator.clipboard.writeText(state.inviteLink!)}>Copy link</button>
      </main>
    );
  }
  return (
    <main>
      <h1>Create institution</h1>
      <form action={action} className="stack">
        <label>
          Name
          <input name="name" required maxLength={120} value={name}
            onChange={(e) => { setName(e.target.value); if (!slugEdited) setSlug(slugFromName(e.target.value)); }} />
        </label>
        <label>
          Name in Bangla (optional)
          <input name="name_bn" maxLength={120} lang="bn" />
        </label>
        <label>
          Short name (for links)
          <input name="slug" required pattern="[a-z0-9-]{3,40}" value={slug}
            onChange={(e) => { setSlug(e.target.value); setSlugEdited(true); }} />
        </label>
        <label>
          Owner&apos;s email
          <input name="owner_email" type="email" required />
        </label>
        <label>
          Owner&apos;s name (optional)
          <input name="owner_name" maxLength={120} />
        </label>
        {state.error && <p role="alert" className="error">{state.error}</p>}
        <button type="submit" disabled={pending}>{pending ? 'Creating…' : 'Create and invite'}</button>
      </form>
    </main>
  );
}
