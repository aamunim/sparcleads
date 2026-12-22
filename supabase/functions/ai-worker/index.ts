import { handle } from './handler.ts';

declare const EdgeRuntime: { waitUntil: (p: Promise<unknown>) => void } | undefined;

Deno.serve((req) =>
  handle(req, {
    env: {
      SUPABASE_URL: Deno.env.get('SUPABASE_URL'),
      SUPABASE_SERVICE_ROLE_KEY: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
      PUSH_SEND_SECRET: Deno.env.get('PUSH_SEND_SECRET'),
      PLATFORM_AI_ANTHROPIC_KEY: Deno.env.get('PLATFORM_AI_ANTHROPIC_KEY'),
      PLATFORM_AI_GEMINI_KEY: Deno.env.get('PLATFORM_AI_GEMINI_KEY'),
    },
    fetch,
    now: () => Date.now(),
    defer: (p) => {
      if (typeof EdgeRuntime !== 'undefined') EdgeRuntime.waitUntil(p);
    },
  })
);
