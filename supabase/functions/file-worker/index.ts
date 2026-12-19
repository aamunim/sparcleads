import { handle } from './handler.ts';

declare const EdgeRuntime: { waitUntil: (p: Promise<unknown>) => void } | undefined;

Deno.serve((req) =>
  handle(req, {
    env: {
      SUPABASE_URL: Deno.env.get('SUPABASE_URL'),
      SUPABASE_SERVICE_ROLE_KEY: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
      PUSH_SEND_SECRET: Deno.env.get('PUSH_SEND_SECRET'),
    },
    fetch,
    now: () => Date.now(),
    uuid: () => crypto.randomUUID(),
    defer: (p) => {
      if (typeof EdgeRuntime !== 'undefined') EdgeRuntime.waitUntil(p);
    },
  })
);
