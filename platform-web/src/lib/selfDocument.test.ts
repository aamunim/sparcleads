import { describe, expect, it } from 'vitest';
import { docValues, fetchSelfDocument, fillText, money, tableRows, wordsBn, wordsEn, type SelfDocument } from './selfDocument';

const doc: SelfDocument = {
  doc_type: 'receipt',
  number: 'R-26-0007',
  status: 'valid',
  issued_at: '2026-12-22T06:00:00Z',
  verify_token: 'x'.repeat(43),
  template: { language: 'bn', blocks: [] },
  values: { name: 'Rahim', amount: 10500, fee_due: '2000' },
  tables: { totals: { full: 12500, discount: null, final: 12500, paid: 10500, due: 2000 }, payments: [{ receipt_no: 'R-1', kind: 'refund', amount: 500, method: 'Cash' }] },
};

describe('selfDocument', () => {
  it('writes money like the app', () => {
    expect([money(1050000.5), money(999), money(1000), money(-100000)]).toEqual(['10,50,000.50', '999', '1,000', '-1,00,000']);
  });
  it('writes amounts in words', () => {
    expect(wordsEn(10500)).toBe('Ten thousand five hundred taka only');
    expect(wordsEn(0)).toBe('Zero taka only');
    expect(wordsEn(12_345_678)).toBe('One crore twenty-three lakh forty-five thousand six hundred seventy-eight taka only');
    expect(wordsBn(10500)).toBe('দশ হাজার পাঁচ শত টাকা মাত্র');
    expect(wordsBn(99)).toBe('নিরানব্বই টাকা মাত্র');
    expect(wordsBn(0)).toBe('শূন্য টাকা মাত্র');
  });
  it('fills the text, unknown names become empty', () => {
    expect(fillText('{name}: ৳{amount} ({amount_in_words_bn}) {nope}', docValues(doc))).toBe('Rahim: ৳10,500 (দশ হাজার পাঁচ শত টাকা মাত্র)');
  });
  it('makes the tables', () => {
    expect(tableRows('totals', doc).map((r) => r[1])).toEqual(['৳12,500', '৳12,500', '৳10,500', '৳2,000']);
    expect(tableRows('payments', doc)[1]).toEqual(['R-1 · Cash', '−৳500', false]);
  });
  it('asks nothing without a session or with a strange key', async () => {
    const never = (() => {
      throw new Error('asked');
    }) as unknown as typeof fetch;
    expect(await fetchSelfDocument('a'.repeat(43), null, 'a'.repeat(20), never)).toBeNull();
    expect(await fetchSelfDocument('a'.repeat(43), 's', '../x', never)).toBeNull();
  });
});
