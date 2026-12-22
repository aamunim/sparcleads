'use client';

import { useActionState, useState } from 'react';
import { slugFromName } from '@/lib/console';
import { Card, PageHeader } from '@/components/console/ui';
import { createInstitution, type CreateState } from '../actions';
import { useT } from '@/components/console/Lang';

export default function NewInstitution() {
  const t = useT();
  const [state, action, pending] = useActionState<CreateState, FormData>(createInstitution, {});
  const [name, setName] = useState('');
  const [slug, setSlug] = useState('');
  const [slugEdited, setSlugEdited] = useState(false);

  if (state.inviteLink) {
    return (
      <main>
        <PageHeader title={t('Institution created')} subtitle={t('Send this invite to the owner. It works for 7 days, for the email you entered.')} />
        <Card>
          <p><code style={{ overflowWrap: 'anywhere' }}>{state.inviteLink}</code></p>
          <p>{t('Code:')} <strong>{state.code}</strong></p>
          <div className="actions">
            <button type="button" onClick={() => navigator.clipboard.writeText(state.inviteLink!)}>{t('Copy link')}</button>
            {state.institutionId && <a className="btn secondary" href={`/console/institutions/${state.institutionId}`}>{t('Open institution')}</a>}
            <a className="btn ghost" href="/console/new">{t('Create another')}</a>
          </div>
        </Card>
      </main>
    );
  }
  return (
    <main>
      <PageHeader title={t('Create institution')} subtitle={t('Creates the institution and an invite link for its owner.')} />
      <form action={action} className="stack card" style={{ maxWidth: 560 }}>
        <label>
          {t('Name')}
          <input name="name" required maxLength={120} value={name}
            onChange={(e) => { setName(e.target.value); if (!slugEdited) setSlug(slugFromName(e.target.value)); }} />
        </label>
        <label>
          {t('Name in Bangla (optional)')}
          <input name="name_bn" maxLength={120} lang="bn" />
        </label>
        <label>
          {t('Short name (for links)')}
          <input name="slug" required pattern="[a-z0-9-]{3,40}" value={slug}
            onChange={(e) => { setSlug(e.target.value); setSlugEdited(true); }} />
        </label>
        <label>
          {t('Owner\'s email')}
          <input name="owner_email" type="email" required />
        </label>
        <label>
          {t('Owner\'s name (optional)')}
          <input name="owner_name" maxLength={120} />
        </label>
        {state.error && <p role="alert" className="error">{state.error}</p>}
        <button type="submit" disabled={pending}>{pending ? t('Creating…') : t('Create and invite')}</button>
      </form>
    </main>
  );
}
