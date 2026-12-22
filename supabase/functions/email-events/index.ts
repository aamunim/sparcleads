import { handle } from './handler.ts';

Deno.serve((req) =>
  handle(req, {
    env: {
      SUPABASE_URL: Deno.env.get('SUPABASE_URL'),
      SUPABASE_SERVICE_ROLE_KEY: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
    },
    fetch,
    now: () => Date.now(),
  })
);
