// Gemini (Google, free tier) over its REST API. The test lists the Flash models the key may use,
// best first (2.5 and later, not lite, not preview); retired 1.x models are never offered.

import { AiError, type JsonAnswer, type JsonAsk, roomFor, shortError } from './ai.ts';

const BASE = 'https://generativelanguage.googleapis.com/v1beta';

type GeminiModel = { name?: string; supportedGenerationMethods?: string[] };

async function problemOf(res: Response): Promise<AiError> {
  let detail = '';
  try {
    detail = JSON.stringify(await res.json());
  } catch {
    detail = res.statusText;
  }
  const msg = shortError(`Gemini ${res.status}: ${detail}`);
  if (
    res.status === 401 || res.status === 403 ||
    (res.status === 400 && /API_KEY_INVALID|API key not valid/i.test(detail))
  ) {
    return new AiError('key_refused', msg);
  }
  if (res.status === 429) return new AiError('quota', msg, 15);
  if (res.status >= 500) return new AiError('busy', msg);
  return new AiError('error', msg);
}

/** Flash models usable for JSON answers, best first. */
export function pickFlash(models: GeminiModel[]): string[] {
  const found: { id: string; major: number; minor: number }[] = [];
  for (const m of models) {
    const id = (m.name ?? '').replace(/^models\//, '');
    const v = /^gemini-(\d+)\.(\d+)-flash(?:-[a-z0-9-]+)?$/.exec(id);
    if (!v) continue;
    if (/lite|preview|exp|image|tts|audio|live|thinking/i.test(id)) continue;
    if (!(m.supportedGenerationMethods ?? []).includes('generateContent')) continue;
    const major = Number(v[1]);
    const minor = Number(v[2]);
    if (major < 2 || (major === 2 && minor < 5)) continue;
    found.push({ id, major, minor });
  }
  found.sort((a, b) =>
    b.major - a.major || b.minor - a.minor || a.id.length - b.id.length || a.id.localeCompare(b.id)
  );
  return found.map((f) => f.id);
}

export async function geminiTest(key: string, fetcher: typeof fetch): Promise<string[]> {
  let res: Response;
  try {
    res = await fetcher(`${BASE}/models?pageSize=200`, {
      headers: { 'x-goog-api-key': key },
      signal: AbortSignal.timeout(20_000),
    });
  } catch (e) {
    throw new AiError('busy', shortError(e));
  }
  if (!res.ok) throw await problemOf(res);
  const body = (await res.json()) as { models?: GeminiModel[] };
  const models = pickFlash(body.models ?? []);
  if (models.length === 0) {
    throw new AiError('error', 'This key cannot use any Gemini Flash model.');
  }
  return models;
}

export async function geminiJson(
  key: string,
  fetcher: typeof fetch,
  ask: JsonAsk,
): Promise<JsonAnswer> {
  let res: Response;
  try {
    res = await fetcher(`${BASE}/models/${encodeURIComponent(ask.model)}:generateContent`, {
      method: 'POST',
      signal: AbortSignal.timeout(75_000),
      headers: { 'x-goog-api-key': key, 'content-type': 'application/json' },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: ask.system }] },
        contents: [{ role: 'user', parts: [{ text: ask.user }] }],
        generationConfig: {
          responseMimeType: 'application/json',
          responseJsonSchema: ask.schema,
          maxOutputTokens: roomFor(ask),
        },
      }),
    });
  } catch (e) {
    throw new AiError('busy', shortError(e));
  }
  if (!res.ok) throw await problemOf(res);
  const body = (await res.json()) as {
    candidates?: { content?: { parts?: { text?: string }[] }; finishReason?: string }[];
    usageMetadata?: {
      promptTokenCount?: number;
      candidatesTokenCount?: number;
      thoughtsTokenCount?: number;
      cachedContentTokenCount?: number;
    };
    modelVersion?: string;
  };
  const u = body.usageMetadata ?? {};
  const usage = {
    in: u.promptTokenCount ?? 0,
    // thinking is paid for like the answer
    out: (u.candidatesTokenCount ?? 0) + (u.thoughtsTokenCount ?? 0),
    cacheRead: u.cachedContentTokenCount ?? 0,
    cacheWrite: 0,
  };
  const failed = (why: string) => new AiError('error', why, undefined, { model: ask.model, usage });
  const cand = body.candidates?.[0];
  if (cand?.finishReason === 'MAX_TOKENS') throw failed('The answer was cut short.');
  const text = (cand?.content?.parts ?? []).map((p) => p.text ?? '').join('');
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch {
    throw failed('The answer was not valid JSON.');
  }
  return { data, model: ask.model, usage };
}
