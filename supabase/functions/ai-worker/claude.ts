// Claude through the official SDK. One client per call (each institution brings its own key); the
// SDK is given our fetch so tests run without the network.

import Anthropic from 'npm:@anthropic-ai/sdk@1.12.0';
import { AiError, type JsonAnswer, type JsonAsk, roomFor, shortError } from './ai.ts';

function client(key: string, fetcher: typeof fetch): Anthropic {
  // Every option is given here, so the SDK never reads the environment (other institutions' work runs here too).
  return new Anthropic({
    apiKey: key,
    authToken: null,
    baseURL: 'https://api.anthropic.com',
    fetch: fetcher,
    maxRetries: 1,
    timeout: 75_000,
  });
}

/** Maps an SDK error to a problem: a refused key or no credit stops Claude; busy only skips this run. */
export function classify(e: unknown): AiError {
  if (e instanceof AiError) return e;
  if (e instanceof Anthropic.AuthenticationError || e instanceof Anthropic.PermissionDeniedError) {
    return new AiError('key_refused', shortError(e));
  }
  if (e instanceof Anthropic.RateLimitError) return new AiError('busy', shortError(e));
  if (e instanceof Anthropic.APIError) {
    if (e.status === 402) return new AiError('no_credit', shortError(e));
    if (e.status === 400 && /credit balance/i.test(e.message)) {
      return new AiError('no_credit', shortError(e));
    }
    if (e.status !== undefined && e.status >= 500) return new AiError('busy', shortError(e));
    return new AiError('error', shortError(e));
  }
  if (e instanceof Anthropic.APIConnectionError) return new AiError('busy', shortError(e));
  return new AiError('error', shortError(e));
}

/** A free check: listing models needs a working key and costs nothing. */
export async function claudeTest(key: string, fetcher: typeof fetch): Promise<void> {
  try {
    await client(key, fetcher).models.list({ limit: 1 });
  } catch (e) {
    throw classify(e);
  }
}

/** One structured answer. The system prompt is cached across leads. */
export async function claudeJson(
  key: string,
  fetcher: typeof fetch,
  ask: JsonAsk,
): Promise<JsonAnswer> {
  let res;
  try {
    res = await client(key, fetcher).messages.create({
      model: ask.model,
      max_tokens: roomFor(ask),
      system: [{ type: 'text', text: ask.system, cache_control: { type: 'ephemeral' } }],
      messages: [{ role: 'user', content: ask.user }],
      output_config: {
        effort: ask.effort ?? 'medium',
        format: { type: 'json_schema', schema: ask.schema },
      },
    });
  } catch (e) {
    throw classify(e);
  }
  const usage = {
    in: res.usage.input_tokens,
    out: res.usage.output_tokens,
    cacheRead: res.usage.cache_read_input_tokens ?? 0,
    cacheWrite: res.usage.cache_creation_input_tokens ?? 0,
  };
  const failed = (why: string) => new AiError('error', why, undefined, { model: res.model, usage });
  if (res.stop_reason === 'refusal') throw failed('Claude declined to answer.');
  if (res.stop_reason === 'max_tokens') throw failed('The answer was cut short.');
  const text = res.content.map((b) => (b.type === 'text' ? b.text : '')).join('');
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch {
    throw failed('The answer was not valid JSON.');
  }
  return { data, model: res.model, usage };
}
