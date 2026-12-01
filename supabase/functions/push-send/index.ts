import { handle } from './handler.ts';

Deno.serve((req) =>
  handle(req, {
    env: {
      SUPABASE_URL: Deno.env.get('SUPABASE_URL'),
      SUPABASE_SERVICE_ROLE_KEY: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
      PUSH_SEND_SECRET: Deno.env.get('PUSH_SEND_SECRET'),
      FCM_SERVICE_ACCOUNT_JSON: Deno.env.get('FCM_SERVICE_ACCOUNT_JSON'),
    },
    fetch,
    now: () => Date.now(),
  })
);
