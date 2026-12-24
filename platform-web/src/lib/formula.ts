import type { FieldDef } from './webForm';

// Calculated own fields (§1.12, D42, D383): the app's formula engine (`shared/…/Formula.kt`) again, for reading only.
// Both run the cases of formula_vectors.json. Rules are checked when the field is saved in the app; here a formula that
// cannot be read, or meets a value of another kind, is simply empty.

export class Day {
  constructor(readonly n: number) {}
  static of(iso: string): Day { return new Day(Math.round(Date.parse(`${iso.slice(0, 10)}T00:00:00Z`) / 86_400_000)); }
  toString() { return new Date(this.n * 86_400_000).toISOString().slice(0, 10); }
}
export type FormulaValue = number | string | boolean | Day | null;
type Node =
  | { t: 'lit'; v: FormulaValue } | { t: 'ref'; key: string } | { t: 'call'; name: string; args: Node[] }
  | { t: 'un'; op: '-' | 'not'; e: Node } | { t: 'bin'; op: string; a: Node; b: Node };

const ISO = /^\d{4}-\d{2}-\d{2}$/;
const DATED = ['age_on', 'days_between'];
/** How many values each function takes; null is any number. */
const FUNCTIONS: Record<string, number | null> = { if: 3, coalesce: null, concat: null, upper: 1, lower: 1, round: 2, age_on: 2, days_between: 2, today: 0 };

function tokens(src: string): { kind: 'num' | 'str' | 'name' | 'op'; text: string }[] {
  const out: ReturnType<typeof tokens> = [];
  const re = /\s+|(\d[\d.]*|\.\d[\d.]*)|'((?:[^']|'')*)'|([\p{L}_][\p{L}\p{Nd}_.]*)|(<=|>=|!=|[-+*/=<>(),])/uy;
  while (re.lastIndex < src.length) {
    const m = re.exec(src);
    if (!m) throw new Error('Cannot read this formula.');
    if (m[1] !== undefined) out.push({ kind: 'num', text: m[1] });
    else if (m[2] !== undefined) out.push({ kind: 'str', text: m[2].replaceAll("''", "'") });
    else if (m[3] !== undefined) out.push({ kind: 'name', text: m[3].toLowerCase() });
    else if (m[4] !== undefined) out.push({ kind: 'op', text: m[4] });
  }
  return out;
}

export function parseFormula(src: string): Node {
  if (src.length > 1000 || !src.trim()) throw new Error('Write a formula.');
  const t = tokens(src);
  let p = 0;
  const eat = (...texts: string[]) => (p < t.length && t[p].kind !== 'str' && texts.includes(t[p].text) ? t[p++].text : null);
  const expect = (text: string) => { if (!eat(text)) throw new Error(`Expected '${text}'.`); };
  const left = (next: () => Node, ...ops: string[]) => () => {
    let n = next();
    for (let op = eat(...ops); op; op = eat(...ops)) n = { t: 'bin', op, a: n, b: next() };
    return n;
  };
  const primary = (): Node => {
    const x = t[p++];
    if (!x) throw new Error('The formula ends too early.');
    if (x.kind === 'num') { const v = Number(x.text); if (Number.isNaN(v)) throw new Error('Not a number.'); return { t: 'lit', v }; }
    if (x.kind === 'str') return { t: 'lit', v: x.text };
    if (x.kind === 'op') { if (x.text !== '(') throw new Error(`Unexpected '${x.text}'.`); const n = or(); expect(')'); return n; }
    if (x.text === 'true' || x.text === 'false') return { t: 'lit', v: x.text === 'true' };
    if (x.text === 'null') return { t: 'lit', v: null };
    if (!eat('(')) return { t: 'ref', key: x.text };
    const args: Node[] = [];
    if (!eat(')')) { do args.push(or()); while (eat(',')); expect(')'); }
    const count = Object.hasOwn(FUNCTIONS, x.text) ? FUNCTIONS[x.text] : undefined;
    if (count === undefined || (count !== null && count !== args.length)) throw new Error(`Unknown function: ${x.text}`);
    // a 'YYYY-MM-DD' text given to a date function is a date
    return { t: 'call', name: x.text, args: DATED.includes(x.text) ? args.map((a) => (a.t === 'lit' && typeof a.v === 'string' && ISO.test(a.v) ? { t: 'lit', v: Day.of(a.v) } : a)) : args };
  };
  const unary = (): Node => (eat('-') ? { t: 'un', op: '-', e: unary() } : primary());
  const add = left(left(unary, '*', '/'), '+', '-');
  const compare = (): Node => { const a = add(); const op = eat('<=', '>=', '!=', '=', '<', '>'); return op ? { t: 'bin', op, a, b: add() } : a; };
  const not = (): Node => (eat('not') ? { t: 'un', op: 'not', e: not() } : compare());
  const or: () => Node = left(left(not, 'and'), 'or');
  const n = or();
  if (p !== t.length) throw new Error(`Unexpected '${t[p].text}'.`);
  return n;
}

function need<K extends 'number' | 'string' | 'boolean'>(v: FormulaValue, kind: K) {
  if (typeof v !== kind) throw new Error('A value of another kind.');
  return v as K extends 'number' ? number : K extends 'string' ? string : boolean;
}
const kindOf = (v: FormulaValue) => (v instanceof Day ? 'day' : typeof v);
/** Half goes to the even side, as in the app. */
const halfEven = (x: number) => { const r = Math.round(x); return Math.abs(x % 1) === 0.5 && r % 2 !== 0 ? r - 1 : r; };
const said = (v: FormulaValue) => (v === null ? '' : typeof v === 'boolean' ? (v ? 'yes' : 'no') : String(v));

export function evalFormula(n: Node, values: (key: string) => FormulaValue, today: Day): FormulaValue {
  const go = (x: Node) => evalFormula(x, values, today);
  switch (n.t) {
    case 'lit': return n.v;
    case 'ref': return values(n.key);
    case 'un': { const v = go(n.e); return v === null ? null : n.op === '-' ? -need(v, 'number') : !need(v, 'boolean'); }
    case 'bin': {
      const a = go(n.a);
      if (a === null) return null;
      const b = go(n.b);
      if (b === null) return null;
      if ('+-*/'.includes(n.op)) {
        const x = need(a, 'number'); const y = need(b, 'number');
        return n.op === '+' ? x + y : n.op === '-' ? x - y : n.op === '*' ? x * y : y === 0 ? null : x / y;
      }
      if (n.op === 'and') return need(a, 'boolean') && need(b, 'boolean');
      if (n.op === 'or') return need(a, 'boolean') || need(b, 'boolean');
      if (kindOf(a) !== kindOf(b)) throw new Error('A value of another kind.');
      const x = a instanceof Day ? a.n : a; const y = b instanceof Day ? b.n : b;
      switch (n.op) { case '=': return x === y; case '!=': return x !== y; case '<': return x < y; case '<=': return x <= y; case '>': return x > y; default: return x >= y; }
    }
    case 'call': {
      const { args } = n;
      if (n.name === 'today') return today;
      if (n.name === 'if') { const c = go(args[0]); return c === null ? null : go(args[need(c, 'boolean') ? 1 : 2]); }
      if (n.name === 'coalesce') { for (const a of args) { const v = go(a); if (v !== null) return v; } return null; }
      if (n.name === 'concat') return args.map((a) => said(go(a))).join('');
      const v = args.map(go);
      if (v.includes(null)) return null;
      if (n.name === 'upper') return need(v[0], 'string').toUpperCase();
      if (n.name === 'lower') return need(v[0], 'string').toLowerCase();
      if (n.name === 'round') { const f = 10 ** Math.min(6, Math.max(0, Math.trunc(need(v[1], 'number')))); return halfEven(need(v[0], 'number') * f) / f; }
      const [a, b] = v;
      if (!(a instanceof Day) || !(b instanceof Day)) throw new Error('Two dates are needed.');
      if (n.name === 'days_between') return b.n - a.n;
      const [from, on] = [String(a), String(b)];
      return Number(on.slice(0, 4)) - Number(from.slice(0, 4)) - (on.slice(5) < from.slice(5) ? 1 : 0);
    }
  }
}

export type Facts = { name?: string | null; created_at?: string | null; score?: number | null };
const dayIn = (at: Date, timeZone: string) => Day.of(at.toLocaleDateString('en-CA', { timeZone }));

/** The own values with every calculated field worked out; what is kept under a formula's key is never shown. */
export function withFormulas(defs: FieldDef[], custom: Record<string, unknown> | null | undefined, facts: Facts, timeZone: string, now = new Date()): Record<string, unknown> {
  const all = { ...(custom ?? {}) };
  const formulas = defs.filter((f) => f.type === 'formula');
  if (!formulas.length) return all;
  const byKey = new Map(defs.map((f) => [f.key, f]));
  const today = dayIn(now, timeZone);
  const value = (key: string, depth: number): FormulaValue => {
    if (key === 'name') return facts.name || null;
    if (key === 'score') return facts.score ?? null;
    if (key === 'created_at') return facts.created_at ? dayIn(new Date(facts.created_at), timeZone) : null;
    const f = byKey.get(key);
    if (!f || depth > 6) return null;
    if (f.type === 'formula') {
      try { return evalFormula(parseFormula(String(f.config.expression ?? '')), (k) => value(k, depth + 1), today); } catch { return null; }
    }
    const v = custom?.[key];
    if (v === undefined || v === null || v === '') return null;
    switch (f.type) {
      case 'integer': case 'decimal': case 'currency': case 'rating': return typeof v === 'number' ? v : null;
      case 'yes_no': return typeof v === 'boolean' ? v : null;
      case 'date': return ISO.test(String(v)) ? Day.of(String(v)) : null;
      case 'dropdown': return (f.config.options ?? []).find((o) => o.key === v)?.label_en ?? String(v);
      default: return typeof v === 'string' ? v : null;
    }
  };
  for (const f of formulas) {
    const v = value(f.key, 0);
    all[f.key] = v instanceof Day ? String(v) : typeof v === 'number' && !Number.isFinite(v) ? null : v;
  }
  return all;
}
