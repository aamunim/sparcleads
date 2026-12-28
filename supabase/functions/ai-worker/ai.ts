// Shared types for the AI providers: the problems the database understands (§7.1 6.1 "Errors per
// provider") and the token usage that goes into the ledger.

export type Problem = 'key_refused' | 'no_credit' | 'busy' | 'quota' | 'error';

export class AiError extends Error {
  constructor(
    readonly problem: Problem,
    message: string,
    readonly pauseMinutes?: number,
    /** Tokens that were used although there is no answer (cut short, refused). */
    readonly spent?: { model: string; usage: Usage },
  ) {
    super(message);
    this.name = 'AiError';
  }
}

export type Usage = { in: number; out: number; cacheRead: number; cacheWrite: number };

export type JsonAsk = {
  model: string;
  effort?: 'low' | 'medium' | 'high';
  /** Stable text (instructions, the college's guidance): cached across calls. */
  system: string;
  /** The changing part (one lead's story, one batch of notes). */
  user: string;
  /** JSON Schema of the answer. */
  schema: Record<string, unknown>;
  /** Room for the answer itself; the room for thinking comes on top (roomFor). */
  maxTokens?: number;
};

export type JsonAnswer = { data: unknown; usage: Usage; model: string };

// The models think before they answer, and the thinking counts in the same limit. Without its own room a
// short answer was cut off before it began (D396). Unused room costs nothing.
const THINKING = { low: 3000, medium: 6000, high: 12_000 };

export function roomFor(ask: JsonAsk): number {
  return (ask.maxTokens ?? 8000) + THINKING[ask.effort ?? 'medium'];
}

/** Short text for the screens and the database (never the key). */
export function shortError(e: unknown): string {
  const text = e instanceof Error ? e.message : String(e);
  return text.replace(/sk-ant-[A-Za-z0-9_-]+/g, 'sk-ant-…').replace(/AIza[A-Za-z0-9_-]+/g, 'AIza…')
    .slice(0, 300);
}
