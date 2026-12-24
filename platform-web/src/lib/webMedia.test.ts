import { describe, expect, it } from 'vitest';
import { canShow, clock, isFileId, isVoicePath, lineAt, sizeText } from './webMedia';

const id = '00000000-0000-4000-8000-000000000001';

describe('voice notes and files of a lead', () => {
  it('open only from their own addresses', () => {
    expect(isVoicePath(`${id}/${id}/${id}.m4a`)).toBe(true);
    for (const bad of ['', `${id}/${id}/files/${id}.pdf`, `${id}/../${id}.m4a`, `${id}/${id}/${id}.m4a?x=1`, `${id}/${id}/x.m4a`]) expect(isVoicePath(bad)).toBe(false);
    expect(isFileId(id)).toBe(true);
    expect(isFileId(`${id}&x=1`)).toBe(false);
  });
  it('are shown only when they cannot run as a page', () => {
    for (const ok of ['image/jpeg', 'application/pdf', 'audio/mp4', 'image/png; charset=x']) expect(canShow(ok)).toBe(true);
    for (const bad of ['image/svg+xml', 'text/html', '', 'application/xhtml+xml']) expect(canShow(bad)).toBe(false);
  });
  it('know the line that is said now', () => {
    const lines = [{ s: 0.4, e: 2, t: 'a' }, { s: 2.5, e: 4, t: 'b' }];
    expect([0, 1, 3, 9].map((x) => lineAt(lines, x))).toEqual([-1, 0, 1, 1]);
  });
  it('say length and size', () => {
    expect(clock(65.9)).toBe('1:05');
    expect(sizeText(420_000)).toBe('410 KB');
    expect(sizeText(3_500_000)).toBe('3.3 MB');
  });
});
