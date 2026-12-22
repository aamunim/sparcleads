import { handle } from './handler.ts';

Deno.serve((req) =>
  handle(req, {
    env: {
      SUPABASE_URL: Deno.env.get('SUPABASE_URL'),
      SUPABASE_SERVICE_ROLE_KEY: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
      PUSH_SEND_SECRET: Deno.env.get('PUSH_SEND_SECRET'),
    },
    fetch,
    connect: (hostname, port) => Deno.connectTls({ hostname, port }),
    now: () => Date.now(),
    // deno-lint-ignore no-explicit-any
    defer: (work) => (globalThis as any).EdgeRuntime?.waitUntil(work),
  })
);
