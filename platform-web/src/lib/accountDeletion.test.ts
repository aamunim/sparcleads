import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { confirmed, deleteWithPassword, sendRequest } from './accountDeletion';

const input = { email: 'asha@test.invalid', password: 'secret-pass', reason: '', confirm: 'delete' };
const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status });
const answers = (...list: Response[]) => vi.fn<typeof fetch>(async () => list.shift() ?? json(204, null));

describe('account deletion page (D300)', () => {
  beforeEach(() => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.test.invalid');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
  });
  afterEach(() => vi.unstubAllEnvs());

  it('needs DELETE, in any case', async () => {
    expect(confirmed(' Delete ')).toBe(true);
    const f = answers();
    expect(await deleteWithPassword({ ...input, confirm: 'yes' }, f)).toEqual({ ok: false, error: 'confirm' });
    expect(f).not.toHaveBeenCalled();
  });

  it('signs in and deletes with that session', async () => {
    const f = answers(json(200, { access_token: 'tok', user: {} }), json(200, { deleted: true }));
    expect(await deleteWithPassword(input, f)).toEqual({ ok: true });
    expect((f.mock.calls[1][1]?.headers as Record<string, string>).authorization).toBe('Bearer tok');
  });

  it('removes the photo after deleting', async () => {
    const f = answers(json(200, { access_token: 'tok', user: { id: 'u1' } }), json(200, { deleted: true }), json(200, {}));
    expect(await deleteWithPassword(input, f)).toEqual({ ok: true });
    expect(String(f.mock.calls[2][0])).toBe('https://db.test.invalid/storage/v1/object/avatars/u1/photo.jpg');
    expect(f.mock.calls[2][1]?.method).toBe('DELETE');
  });

  it('refuses a wrong password', async () => {
    expect(await deleteWithPassword(input, answers(json(400, {})))).toEqual({ ok: false, error: 'wrong' });
  });

  it('never deletes a two-step account with the password alone', async () => {
    const f = answers(json(200, { access_token: 'tok', user: { factors: [{ status: 'verified' }] } }));
    expect(await deleteWithPassword(input, f)).toEqual({ ok: false, error: 'two_step' });
    expect(f.mock.calls.some(([url]) => String(url).includes('delete_my_account'))).toBe(false);
  });

  it('passes on why the server refused', async () => {
    const message = 'You are the only Owner of Test One. Make someone else Owner first.';
    const f = answers(json(200, { access_token: 'tok', user: {} }), json(400, { code: '55000', message }));
    expect(await deleteWithPassword(input, f)).toEqual({ ok: false, error: 'refused', message });
  });

  it('sends a request and reports the limit', async () => {
    const req = { name: 'Asha', contact: '01300000131', note: '' };
    expect(await sendRequest(req, answers(json(200, true)))).toEqual({ ok: true });
    expect(await sendRequest(req, answers(json(400, { code: '54000' })))).toEqual({ ok: false, error: 'busy' });
    expect(await sendRequest({ ...req, contact: '123' }, answers())).toEqual({ ok: false, error: 'input' });
  });
});
