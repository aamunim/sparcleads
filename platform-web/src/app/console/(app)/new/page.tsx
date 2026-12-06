'use client';

import { useActionState, useState } from 'react';
import { slugFromName } from '@/lib/console';
import { Card, PageHeader } from '@/components/console/ui';
import { createInstitution, type CreateState } from '../actions';

export default function NewInstitution() {
  const [state, action, pending] = useActionState<CreateState, FormData>(createInstitution, {});
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [slugEdited, setSlugEdited] = useState(false);

  if (state.inviteLink) {
    return (
      <main>
        <PageHeader title="Institution created" subtitle="Send this invite to the owner. It works for 7 days, for the email you entered." />
        <Card>
          <p><code style={{ overflowWrap: 'anywhere' }}>{state.inviteLink}</code></p>
          <p>Code: <strong>{state.code}</strong></p>
          <div className="actions">
            <button type="button" onClick={() => navigator.clipboard.writeText(state.inviteLink!)}>Copy link</button>
            {state.institutionId && <a className="btn secondary" href={`/console/institutions/${state.institutionId}`}>Open institution</a>}
            <a className="btn ghost" href="/console/new">Create another</a>
          </div>
        </Card>
      </main>
    );
  }
  return (
    <main>
      <PageHeader title="Create institution" subtitle="Creates the institution and an invite link for its owner." />
      <form action={action} className="stack card" style={{ maxWidth: 560 }}>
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
